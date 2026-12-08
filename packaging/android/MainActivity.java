package io.github.yinyouxie.mochitree;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.view.WindowInsets;
import android.webkit.PermissionRequest;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebMessage;
import android.webkit.WebMessagePort;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public final class MainActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final Uri ORIGIN = Uri.parse("https://" + HOST);
    private static final String START_PAGE = ORIGIN + "/assets/index.html";
    private static final int PICK_FILE = 10;
    private static final int SAVE_IMAGE = 11;
    private static final int WEB_MEDIA_PERMISSION = 12;
    private static final String PNG_PREFIX = "data:image/png;base64,";
    private static final Map<String, String> ASSET_HEADERS;
    static {
        Map<String, String> headers = new HashMap<>();
        headers.put("X-Content-Type-Options", "nosniff");
        headers.put("Cache-Control", "no-store");
        ASSET_HEADERS = Collections.unmodifiableMap(headers);
    }

    private WebView player;
    private ValueCallback<Uri[]> fileSelection;
    private PermissionRequest pendingPermission;
    private WebMessagePort postcardPort;
    private byte[] pendingPostcard;
    private volatile StageUpdates stageUpdate;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout frame = new FrameLayout(this);
        frame.setBackgroundColor(Color.rgb(10, 13, 22));
        if (Build.VERSION.SDK_INT >= 35) {
            frame.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                Insets keyboard = insets.getInsets(WindowInsets.Type.ime());
                view.setPadding(safe.left, safe.top, safe.right, Math.max(safe.bottom, keyboard.bottom));
                return WindowInsets.CONSUMED;
            });
        }
        player = new WebView(this);
        player.setBackgroundColor(Color.rgb(10, 13, 22));
        player.getSettings().setJavaScriptEnabled(true);
        player.getSettings().setDomStorageEnabled(true);
        player.getSettings().setAllowFileAccess(false);
        player.getSettings().setAllowContentAccess(true);
        player.getSettings().setMediaPlaybackRequiresUserGesture(true);
        player.setWebViewClient(new StageClient());
        player.setWebChromeClient(new StageChrome());
        frame.addView(player, new FrameLayout.LayoutParams(-1, -1));
        setContentView(frame);
        frame.requestApplyInsets();
        File data = getFilesDir();
        new Thread(() -> {
            StageUpdates cached = StageUpdates.load(data);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                stageUpdate = cached;
                player.loadUrl(START_PAGE);
            });
            StageUpdates.refresh(data, cached);
        }, "mochitree-update").start();
    }

    private static boolean isAppOrigin(Uri address) {
        return "https".equals(address.getScheme()) && HOST.equals(address.getHost()) && address.getPort() == -1;
    }

    private static boolean isStage(Uri address) {
        return isAppOrigin(address) && "/assets/index.html".equals(address.getPath());
    }

    private final class StageClient extends WebViewClient {
        @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri address = request.getUrl();
            if (request.isForMainFrame() && isStage(address)) return false;
            String scheme = address.getScheme();
            if (request.isForMainFrame() && request.hasGesture() && !isAppOrigin(address)
                    && ("https".equals(scheme) || "http".equals(scheme))) {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, address));
                } catch (ActivityNotFoundException error) {
                    toast("没有可用的浏览器。");
                }
            }
            return true;
        }

        @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
            Uri address = request.getUrl();
            if (!isAppOrigin(address) || !"GET".equals(request.getMethod())) return missing();
            String path = address.getPath();
            if (path == null || !path.matches("/assets/(index\\.html|native\\.js|app-icon\\.png|scenery/[a-z0-9-]+\\.jpg|hands/[a-z0-9_.-]+)")) return missing();
            try {
                String asset = path.substring("/assets/".length());
                StageUpdates update = stageUpdate;
                byte[] overrides = update == null ? null : update.asset(asset);
                InputStream body = overrides == null ? getAssets().open(asset) : new ByteArrayInputStream(overrides);
                return new WebResourceResponse(mimeType(path), path.endsWith(".html") || path.endsWith(".js") ? "utf-8" : null,
                    200, "OK", ASSET_HEADERS, body);
            } catch (IOException error) {
                return missing();
            }
        }

        @Override public void onPageFinished(WebView view, String url) {
            if (!isStage(Uri.parse(url))) return;
            if (postcardPort != null) postcardPort.close();
            WebMessagePort[] pair = view.createWebMessageChannel();
            postcardPort = pair[0];
            postcardPort.setWebMessageCallback(new WebMessagePort.WebMessageCallback() {
                @Override public void onMessage(WebMessagePort port, WebMessage message) {
                    savePostcard(message.getData());
                }
            });
            view.postWebMessage(new WebMessage("mochitree-postcard-port", new WebMessagePort[]{ pair[1] }), ORIGIN);
        }
    }

    private final class StageChrome extends WebChromeClient {
        @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
            if (fileSelection != null) fileSelection.onReceiveValue(null);
            fileSelection = callback;
            Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            picker.addCategory(Intent.CATEGORY_OPENABLE);
            String[] types = java.util.Arrays.stream(params.getAcceptTypes())
                .filter(type -> type.contains("/"))
                .map(String::trim)
                .toArray(String[]::new);
            boolean midi = java.util.Arrays.stream(types).anyMatch(type -> type.contains("midi"));
            picker.setType(types.length == 1 && !midi ? types[0] : "*/*");
            if (types.length > 1 && !midi) picker.putExtra(Intent.EXTRA_MIME_TYPES, types);
            try {
                startActivityForResult(picker, PICK_FILE);
            } catch (ActivityNotFoundException error) {
                fileSelection = null;
                callback.onReceiveValue(null);
                toast("设备上没有文件选择器。");
            }
            return true;
        }

        @Override public void onPermissionRequest(PermissionRequest request) {
            if (!isAppOrigin(request.getOrigin()) || pendingPermission != null) {
                request.deny();
                return;
            }
            List<String> permissions = new ArrayList<>();
            for (String resource : request.getResources()) {
                String permission = androidPermission(resource);
                if (permission != null && checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED
                        && !permissions.contains(permission)) permissions.add(permission);
            }
            if (permissions.isEmpty()) grantAvailableMedia(request);
            else {
                pendingPermission = request;
                requestPermissions(permissions.toArray(new String[0]), WEB_MEDIA_PERMISSION);
            }
        }

        @Override public void onPermissionRequestCanceled(PermissionRequest request) {
            if (pendingPermission == request) pendingPermission = null;
        }
    }

    private static String androidPermission(String resource) {
        if (PermissionRequest.RESOURCE_VIDEO_CAPTURE.equals(resource)) return Manifest.permission.CAMERA;
        if (PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(resource)) return Manifest.permission.RECORD_AUDIO;
        return null;
    }

    private void grantAvailableMedia(PermissionRequest request) {
        List<String> available = new ArrayList<>();
        for (String resource : request.getResources()) {
            String permission = androidPermission(resource);
            if (permission != null && checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) available.add(resource);
        }
        if (available.isEmpty()) request.deny();
        else request.grant(available.toArray(new String[0]));
    }

    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(code, permissions, results);
        if (code == WEB_MEDIA_PERMISSION && pendingPermission != null) {
            PermissionRequest request = pendingPermission;
            pendingPermission = null;
            grantAvailableMedia(request);
        }
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        Uri uri = result == RESULT_OK && data != null ? data.getData() : null;
        if (uri != null && !"content".equals(uri.getScheme())) uri = null;
        if (request == PICK_FILE && fileSelection != null) {
            ValueCallback<Uri[]> selection = fileSelection;
            fileSelection = null;
            selection.onReceiveValue(uri == null ? null : new Uri[]{ uri });
        }
        if (request == SAVE_IMAGE) {
            byte[] postcard = pendingPostcard;
            pendingPostcard = null;
            if (uri != null && postcard != null) writePostcard(uri, postcard);
        }
    }

    private void savePostcard(String data) {
        if (pendingPostcard != null || data == null || !data.startsWith(PNG_PREFIX) || data.length() > 16000000) return;
        try {
            pendingPostcard = Base64.decode(data.substring(PNG_PREFIX.length()), Base64.DEFAULT);
            Intent saver = new Intent(Intent.ACTION_CREATE_DOCUMENT);
            saver.addCategory(Intent.CATEGORY_OPENABLE);
            saver.setType("image/png");
            saver.putExtra(Intent.EXTRA_TITLE, "MochiTree.png");
            startActivityForResult(saver, SAVE_IMAGE);
        } catch (IllegalArgumentException | ActivityNotFoundException error) {
            pendingPostcard = null;
            toast("无法保存图片。");
        }
    }

    private void writePostcard(Uri uri, byte[] postcard) {
        new Thread(() -> {
            try (OutputStream file = getContentResolver().openOutputStream(uri, "w")) {
                if (file == null) throw new IOException("Missing output stream");
                file.write(postcard);
            } catch (IOException | SecurityException error) {
                runOnUiThread(() -> toast("无法保存图片。"));
                return;
            }
            runOnUiThread(() -> toast("已保存图片。"));
        }, "mochitree-postcard").start();
    }

    private void toast(String message) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
    }

    private static String mimeType(String path) {
        if (path.endsWith(".html")) return "text/html";
        if (path.endsWith(".png")) return "image/png";
        if (path.endsWith(".jpg")) return "image/jpeg";
        if (path.endsWith(".js")) return "text/javascript";
        if (path.endsWith(".wasm")) return "application/wasm";
        return "application/octet-stream";
    }

    private static WebResourceResponse missing() {
        return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found",
            Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
    }

    @Override protected void onPause() {
        player.evaluateJavascript("window.dispatchEvent(new Event('pagehide'))", null);
        player.onPause();
        super.onPause();
    }

    @Override protected void onResume() {
        super.onResume();
        player.onResume();
    }

    @Override protected void onDestroy() {
        if (postcardPort != null) postcardPort.close();
        if (fileSelection != null) fileSelection.onReceiveValue(null);
        ((FrameLayout) player.getParent()).removeView(player);
        player.destroy();
        super.onDestroy();
    }
}
