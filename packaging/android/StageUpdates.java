package io.github.yinyouxie.mochitree;

import android.util.Base64;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.DigestInputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import javax.net.ssl.HttpsURLConnection;

final class StageUpdates {
    private static final String FEED = "https://yinyouxie.github.io/mochitree-winter-stage/updates/v1/";
    private static final String CACHE_NAME = "mochi-stage-v1.bin";
    private static final int MAX_ZIP = 16 * 1024 * 1024;
    private static final int MAX_STAGE = 24 * 1024 * 1024;

    private final String revision;
    private final Map<String, byte[]> assets;

    private StageUpdates(String revision, Map<String, byte[]> assets) {
        this.revision = revision;
        this.assets = assets;
    }

    byte[] asset(String path) { return assets.get(path); }

    static StageUpdates load(File directory) {
        File cache = new File(directory, CACHE_NAME);
        if (!cache.isFile() || cache.length() < 32 || cache.length() > MAX_ZIP + 32) return null;
        try (InputStream file = Files.newInputStream(cache.toPath())) {
            byte[] data = read(file, MAX_ZIP + 32);
            byte[] digest = Arrays.copyOf(data, 32);
            byte[] bundle = Arrays.copyOfRange(data, 32, data.length);
            if (MessageDigest.isEqual(digest, sha256(bundle))) return unpack(bundle);
        } catch (IOException ignored) {
            // The bundled stage remains available when the cache cannot be used.
        }
        return null;
    }

    static void refresh(File directory, StageUpdates current) {
        File temporary = null;
        try {
            long deadline = System.nanoTime() + 12_000_000_000L;
            String[] manifest = new String(fetch("release.txt", 256, deadline), StandardCharsets.US_ASCII)
                .trim().split("\\r?\\n");
            if (manifest.length != 2 || !manifest[0].matches("[0-9a-f]{40}")
                    || !manifest[1].matches("[A-Za-z0-9+/]{43}=")) return;
            String revision = manifest[0];
            if (current != null && revision.equals(current.revision)) return;
            byte[] digest = Base64.decode(manifest[1], Base64.NO_WRAP);
            byte[] bundle = fetch("stage.zip?revision=" + revision, MAX_ZIP, deadline);
            if (!MessageDigest.isEqual(digest, sha256(bundle)) || !revision.equals(unpack(bundle).revision)) return;
            temporary = File.createTempFile("mochi-stage-", ".tmp", directory);
            try (FileOutputStream stream = new FileOutputStream(temporary)) {
                stream.write(digest);
                stream.write(bundle);
            }
            Files.move(temporary.toPath(), new File(directory, CACHE_NAME).toPath(),
                StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException | IllegalArgumentException ignored) {
            // An interrupted or invalid download leaves the previous cache in place.
        } finally {
            if (temporary != null) temporary.delete();
        }
    }

    private static StageUpdates unpack(byte[] bundle) throws IOException {
        Map<String, byte[]> files = new HashMap<>();
        int remaining = MAX_STAGE;
        try (ZipInputStream archive = new ZipInputStream(new ByteArrayInputStream(bundle))) {
            for (ZipEntry entry; (entry = archive.getNextEntry()) != null; ) {
                String name = entry.getName();
                if (!name.matches("revision\\.txt|index\\.html|app-icon\\.png|scenery/[a-z0-9-]+\\.jpg")
                        || files.containsKey(name) || files.size() >= 32) throw new IOException("Invalid update asset");
                byte[] data = read(archive, remaining);
                if (data.length == 0) throw new IOException("Empty update asset");
                remaining -= data.length;
                files.put(name, data);
            }
        }
        byte[] marker = files.remove("revision.txt");
        byte[] index = files.get("index.html");
        if (marker == null || marker.length != 40 || index == null || !files.containsKey("app-icon.png"))
            throw new IOException("Incomplete update");
        String revision = new String(marker, StandardCharsets.US_ASCII);
        if (!revision.matches("[0-9a-f]{40}") || !new String(index, StandardCharsets.UTF_8)
                .contains("<meta name=\"mochi-stage-revision\" content=\"" + revision + "\">"))
            throw new IOException("Incorrect update revision");
        return new StageUpdates(revision, files);
    }

    private static byte[] fetch(String path, int limit, long deadline) throws IOException {
        HttpsURLConnection request = (HttpsURLConnection) new URL(FEED + path).openConnection();
        request.setInstanceFollowRedirects(false);
        request.setConnectTimeout(4000);
        request.setReadTimeout(4000);
        request.setUseCaches(false);
        request.setRequestProperty("Cache-Control", "no-cache");
        try {
            if (request.getResponseCode() != 200 || request.getContentLengthLong() > limit)
                throw new IOException("Update unavailable");
            try (InputStream stream = request.getInputStream()) { return read(stream, limit, deadline); }
        } finally { request.disconnect(); }
    }

    private static byte[] read(InputStream stream, int limit) throws IOException {
        return read(stream, limit, Long.MAX_VALUE);
    }

    private static byte[] read(InputStream stream, int limit, long deadline) throws IOException {
        ByteArrayOutputStream result = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        for (int count; (count = stream.read(buffer)) != -1; ) {
            if ((deadline != Long.MAX_VALUE && System.nanoTime() - deadline > 0) || count > limit - result.size())
                throw new IOException("Update limit exceeded");
            result.write(buffer, 0, count);
        }
        return result.toByteArray();
    }

    private static byte[] sha256(byte[] data) {
        try { return MessageDigest.getInstance("SHA-256").digest(data); }
        catch (NoSuchAlgorithmException error) { throw new AssertionError(error); }
    }
}
