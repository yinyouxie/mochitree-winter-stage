using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

[assembly: TargetFramework(".NETFramework,Version=v4.8")]
[assembly: AssemblyTitle("冬夜奶娃演奏台")]
[assembly: AssemblyDescription("冬夜奶娃演奏台")]
[assembly: AssemblyProduct("冬夜奶娃演奏台")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new StageWindow());
    }
}

internal sealed class StageWindow : Form
{
    private const string AppTitle = "冬夜奶娃演奏台";
    private const string AppHost = "appassets.androidplatform.net";
    private const string StartPage = "https://" + AppHost + "/index.html";
    private const string PngPrefix = "data:image/png;base64,";
    private const string RuntimeDownload = "https://developer.microsoft.com/microsoft-edge/webview2/#download";
    private const string OnlineStage = "https://yinyouxie.github.io/mochitree-winter-stage/";
    private readonly WebView2 stage;

    public StageWindow()
    {
        Text = AppTitle;
        BackColor = Color.FromArgb(10, 13, 22);
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(1160, 760);
        MinimumSize = new Size(440, 380);
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        stage = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = BackColor };
        Controls.Add(stage);
        Shown += Start;
    }

    private async void Start(object sender, EventArgs args)
    {
        try
        {
            await LoadStage();
        }
        catch (WebView2RuntimeNotFoundException)
        {
            using (var dialog = new Form())
            {
                dialog.Text = AppTitle;
                dialog.StartPosition = FormStartPosition.CenterParent;
                dialog.FormBorderStyle = FormBorderStyle.FixedDialog;
                dialog.MaximizeBox = false;
                dialog.MinimizeBox = false;
                dialog.ClientSize = new Size(370, 115);
                dialog.Controls.Add(new Label {
                    Text = "需要安装 Microsoft Edge WebView2 Runtime 才能启动。",
                    Location = new Point(14, 15), AutoSize = true
                });
                var download = new Button { Text = "下载运行时", Location = new Point(14, 56), AutoSize = true };
                var online = new Button { Text = "打开网页版", Location = new Point(124, 56), AutoSize = true };
                download.Click += (_, __) => OpenInBrowser(new Uri(RuntimeDownload));
                online.Click += (_, __) => OpenInBrowser(new Uri(OnlineStage));
                dialog.Controls.Add(download);
                dialog.Controls.Add(online);
                dialog.ShowDialog(this);
            }
            Close();
        }
        catch (Exception error)
        {
            if (IsDisposed) return;
            MessageBox.Show(this, "无法启动演奏台。\n\n" + error.Message, AppTitle,
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            Close();
        }
    }

    private async Task LoadStage()
    {
        var assets = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "stage");
        if (!File.Exists(Path.Combine(assets, "index.html")))
            throw new FileNotFoundException("应用文件不完整。请重新运行安装程序。");
        var profile = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "MochiTree", "WebView2");
        var environment = await CoreWebView2Environment.CreateAsync(null, profile);
        await stage.EnsureCoreWebView2Async(environment);
        var updateDirectory = Path.Combine(environment.UserDataFolder, "StageUpdates");
        var update = await Task.Run(() => StageUpdates.Load(updateDirectory));
        if (IsDisposed) return;
        var web = stage.CoreWebView2;
        web.Settings.AreDevToolsEnabled = false;
        web.Settings.AreDefaultContextMenusEnabled = false;
        web.Settings.AreHostObjectsAllowed = false;
        web.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
            CoreWebView2WebResourceRequestSourceKinds.All);
        web.WebResourceRequested += (sender, args) =>
        {
            Uri address;
            if (!Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out address)
                || ((address.Scheme == "https" || address.Scheme == "http") && !IsAppOrigin(address)))
                args.Response = environment.CreateWebResourceResponse(null, 403, "Forbidden", "");
            else if (IsAppOrigin(address))
                args.Response = LocalAsset(environment, args.Request.Method, address.AbsolutePath, assets, update);
        };
        web.NavigationStarting += (sender, args) =>
        {
            Uri address;
            if (Uri.TryCreate(args.Uri, UriKind.Absolute, out address) && IsStage(address)) return;
            args.Cancel = true;
            if (args.IsUserInitiated) OpenInBrowser(address);
        };
        web.NewWindowRequested += (sender, args) =>
        {
            args.Handled = true;
            Uri address;
            if (args.IsUserInitiated && Uri.TryCreate(args.Uri, UriKind.Absolute, out address))
                OpenInBrowser(address);
        };
        web.PermissionRequested += (sender, args) =>
        {
            Uri address;
            if (!Uri.TryCreate(args.Uri, UriKind.Absolute, out address) || !IsAppOrigin(address))
                args.State = CoreWebView2PermissionState.Deny;
        };
        web.WebMessageReceived += SavePostcard;
        web.Navigate(StartPage);
        await Task.Run(() => StageUpdates.Refresh(updateDirectory, update));
    }

    private static CoreWebView2WebResourceResponse LocalAsset(CoreWebView2Environment environment,
        string method, string urlPath, string assets, StageUpdates update)
    {
        var path = urlPath.TrimStart('/');
        if (method != "GET" || !System.Text.RegularExpressions.Regex.IsMatch(path,
                "\\A(?:index\\.html|native\\.js|app-icon\\.png|scenery/[a-z0-9-]+\\.jpg|hands/[a-z0-9_.-]+)\\z"))
            return environment.CreateWebResourceResponse(null, 404, "Not Found", "");
        try
        {
            var cached = update == null ? null : update.Asset(path);
            Stream body = cached != null ? (Stream)new MemoryStream(cached, false) : File.OpenRead(Path.Combine(assets, path));
            return environment.CreateWebResourceResponse(body, 200, "OK", "Content-Type: " + MimeType(path)
                + "\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff");
        }
        catch (IOException) { return environment.CreateWebResourceResponse(null, 404, "Not Found", ""); }
        catch (UnauthorizedAccessException) { return environment.CreateWebResourceResponse(null, 403, "Forbidden", ""); }
    }

    private static string MimeType(string path)
    {
        switch (Path.GetExtension(path))
        {
            case ".html": return "text/html; charset=utf-8";
            case ".js": return "text/javascript; charset=utf-8";
            case ".png": return "image/png";
            case ".jpg": return "image/jpeg";
            case ".wasm": return "application/wasm";
            default: return "application/octet-stream";
        }
    }

    private static bool IsAppOrigin(Uri address)
    {
        return address.Scheme == "https" && address.Host == AppHost && address.IsDefaultPort;
    }

    private static bool IsStage(Uri address)
    {
        return IsAppOrigin(address) && address.AbsolutePath == "/index.html";
    }

    private static void OpenInBrowser(Uri address)
    {
        if (address == null || (address.Scheme != "https" && address.Scheme != "http"))
            return;
        try { Process.Start(new ProcessStartInfo(address.AbsoluteUri) { UseShellExecute = true }); }
        catch (System.ComponentModel.Win32Exception)
        {
            MessageBox.Show("没有可用的浏览器。", AppTitle, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
    }

    private void SavePostcard(object sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        Uri origin;
        if (!Uri.TryCreate(args.Source, UriKind.Absolute, out origin) || !IsStage(origin)) return;
        string data;
        try { data = args.TryGetWebMessageAsString(); }
        catch (ArgumentException) { return; }
        catch (COMException) { return; }
        if (data == null || data.Length > 16000000 || !data.StartsWith(PngPrefix, StringComparison.Ordinal)) return;
        byte[] postcard;
        try { postcard = Convert.FromBase64String(data.Substring(PngPrefix.Length)); }
        catch (FormatException) { return; }
        using (var dialog = new SaveFileDialog { FileName = "MochiTree.png", Filter = "PNG 图片|*.png", DefaultExt = "png" })
        {
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            try { File.WriteAllBytes(dialog.FileName, postcard); }
            catch (IOException) { ShowSaveError(); }
            catch (UnauthorizedAccessException) { ShowSaveError(); }
        }
    }

    private void ShowSaveError()
    {
        MessageBox.Show(this, "无法保存图片。", AppTitle, MessageBoxButtons.OK, MessageBoxIcon.Error);
    }
}
