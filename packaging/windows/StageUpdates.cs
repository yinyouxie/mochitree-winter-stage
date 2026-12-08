using System;
using System.Collections.Generic;
using System.Configuration;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

internal sealed class StageUpdates
{
    private const string Feed = "https://yinyouxie.github.io/mochitree-winter-stage/updates/v1/";
    private const string CacheName = "mochi-stage-v1.bin";
    private const int MaxZipBytes = 16 * 1024 * 1024;
    private const int MaxStageBytes = 24 * 1024 * 1024;
    private readonly string revision;
    private readonly Dictionary<string, byte[]> assets;

    private StageUpdates(string revision, Dictionary<string, byte[]> assets)
    {
        this.revision = revision;
        this.assets = assets;
    }

    public byte[] Asset(string path)
    {
        byte[] file;
        return assets.TryGetValue(path, out file) ? file : null;
    }

    public static StageUpdates Load(string directory)
    {
        var cache = Path.Combine(directory, CacheName);
        try
        {
            using (var file = File.OpenRead(cache))
            {
                if (file.Length < 32 || file.Length > MaxZipBytes + 32) return null;
                var digest = new byte[32];
                if (file.Read(digest, 0, digest.Length) != digest.Length) return null;
                var bundle = ReadBytes(file, MaxZipBytes);
                return EqualDigest(digest, Sha256(bundle)) ? Unpack(bundle) : null;
            }
        }
        catch (IOException) { return null; }
        catch (InvalidDataException) { return null; }
        catch (UnauthorizedAccessException) { return null; }
    }

    public static async Task Refresh(string directory, StageUpdates current)
    {
        string temporary = null;
        try
        {
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            using (var client = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false }))
            using (var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(12)))
            {
                client.DefaultRequestHeaders.CacheControl = new System.Net.Http.Headers.CacheControlHeaderValue { NoCache = true };
                var manifest = Encoding.ASCII.GetString(await Fetch(client, "release.txt", 256, deadline.Token))
                    .Trim().Split('\n');
                if (manifest.Length != 2) return;
                var revision = manifest[0].TrimEnd('\r');
                if (!Regex.IsMatch(revision, "\\A[0-9a-f]{40}\\z") || (current != null && current.revision == revision)) return;
                var digest = Convert.FromBase64String(manifest[1]);
                if (digest.Length != 32) return;
                var bundle = await Fetch(client, "stage.zip?revision=" + revision, MaxZipBytes, deadline.Token);
                if (!EqualDigest(digest, Sha256(bundle)) || Unpack(bundle).revision != revision) return;
                Directory.CreateDirectory(directory);
                temporary = Path.Combine(directory, "stage-" + Guid.NewGuid().ToString("N") + ".tmp");
                using (var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write))
                {
                    file.Write(digest, 0, digest.Length);
                    file.Write(bundle, 0, bundle.Length);
                }
                var cache = Path.Combine(directory, CacheName);
                if (File.Exists(cache)) File.Replace(temporary, cache, null);
                else File.Move(temporary, cache);
            }
        }
        catch (HttpRequestException) { }
        catch (OperationCanceledException) { }
        catch (IOException) { }
        catch (InvalidDataException) { }
        catch (UnauthorizedAccessException) { }
        catch (FormatException) { }
        catch (ConfigurationErrorsException) { }
        catch (TypeInitializationException) { }
        finally
        {
            if (temporary != null)
            {
                try { File.Delete(temporary); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }
    }

    private static StageUpdates Unpack(byte[] bundle)
    {
        var files = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        int remaining = MaxStageBytes;
        using (var archive = new ZipArchive(new MemoryStream(bundle, false), ZipArchiveMode.Read))
        {
            if (archive.Entries.Count > 32) throw new InvalidDataException("Too many update files");
            foreach (var entry in archive.Entries)
            {
                string name = entry.FullName;
                if (!Regex.IsMatch(name, "\\A(?:revision\\.txt|index\\.html|app-icon\\.png|scenery/[a-z0-9-]+\\.jpg)\\z")
                    || files.ContainsKey(name) || entry.Length < 1 || entry.Length > remaining)
                    throw new InvalidDataException("Invalid update asset");
                using (var content = entry.Open())
                {
                    byte[] data = ReadBytes(content, remaining);
                    if (data.Length != entry.Length) throw new InvalidDataException("Incomplete update asset");
                    remaining -= data.Length;
                    files.Add(name, data);
                }
            }
        }
        byte[] marker, index;
        if (!files.TryGetValue("revision.txt", out marker) || !files.TryGetValue("index.html", out index)
            || !files.ContainsKey("app-icon.png")) throw new InvalidDataException("Incomplete update");
        string revision = Encoding.ASCII.GetString(marker);
        if (!Regex.IsMatch(revision, "\\A[0-9a-f]{40}\\z") || !Encoding.UTF8.GetString(index)
                .Contains("<meta name=\"mochi-stage-revision\" content=\"" + revision + "\">"))
            throw new InvalidDataException("Incorrect update revision");
        files.Remove("revision.txt");
        return new StageUpdates(revision, files);
    }

    private static async Task<byte[]> Fetch(HttpClient client, string path, int limit, CancellationToken deadline)
    {
        using (var response = await client.GetAsync(Feed + path, HttpCompletionOption.ResponseHeadersRead, deadline))
        {
            response.EnsureSuccessStatusCode();
            if (response.Content.Headers.ContentLength > limit) throw new InvalidDataException("Update too large");
            using (var stream = await response.Content.ReadAsStreamAsync())
            using (var bytes = new MemoryStream())
            {
                var buffer = new byte[8192];
                for (int count; (count = await stream.ReadAsync(buffer, 0, buffer.Length, deadline)) != 0; )
                {
                    if (count > limit - bytes.Length) throw new InvalidDataException("Update too large");
                    bytes.Write(buffer, 0, count);
                }
                return bytes.ToArray();
            }
        }
    }

    private static byte[] ReadBytes(Stream stream, int limit)
    {
        using (var bytes = new MemoryStream())
        {
            var buffer = new byte[8192];
            for (int count; (count = stream.Read(buffer, 0, buffer.Length)) != 0; )
            {
                if (count > limit - bytes.Length) throw new InvalidDataException("Update too large");
                bytes.Write(buffer, 0, count);
            }
            return bytes.ToArray();
        }
    }

    private static byte[] Sha256(byte[] data)
    {
        using (var sha = SHA256.Create()) return sha.ComputeHash(data);
    }

    private static bool EqualDigest(byte[] left, byte[] right)
    {
        if (left.Length != right.Length) return false;
        int difference = 0;
        for (int i = 0; i < left.Length; i++) difference |= left[i] ^ right[i];
        return difference == 0;
    }
}
