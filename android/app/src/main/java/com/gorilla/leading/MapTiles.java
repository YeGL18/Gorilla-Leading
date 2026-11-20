package com.gorilla.leading;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.AtomicFile;
import android.util.LruCache;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.Arrays;
import java.util.Comparator;
import java.util.Locale;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

final class MapTiles implements AutoCloseable {
    private static final long WEEK = 604_800_000;
    private static final int MAX_TILE = 524_288;
    private static final long CACHE_LIMIT = 64L * 1024 * 1024;

    record Tile(int zoom, int x, int y, boolean satellite, String labelLanguage) {
        Tile(int zoom, int x, int y, boolean satellite) { this(zoom, x, y, satellite, ""); }
        Tile labels(String language) { return new Tile(zoom, x, y, satellite, language); }
        String path() { return zoom + "/" + x + "/" + y + ".png"; }
        String cacheKey() {
            String prefix = !labelLanguage.isEmpty() ? "labels-" + labelLanguage + "-"
                : satellite ? "sat-" + BuildConfig.SATELLITE_TILE_URL.hashCode() + "-" : "";
            return prefix + zoom + "-" + x + "-" + y;
        }
        String url() {
            if (!labelLanguage.isEmpty()) return "https://mapapi.hkmapservice.gov.hk/gs/api/v1.0.0/xyz/label/hk/"
                + labelLanguage + "/WGS84/" + path();
            if (!satellite) return "https://tile.openstreetmap.org/" + path();
            return BuildConfig.SATELLITE_TILE_URL.replace("{z}", Integer.toString(zoom))
                .replace("{x}", Integer.toString(x)).replace("{y}", Integer.toString(y));
        }
    }

    private record Cached(long expires, String etag, long modified, byte[] image) {
        Bitmap bitmap() {
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(image, 0, image.length, bounds);
            if (bounds.outWidth != 256 || bounds.outHeight != 256) return null;
            return BitmapFactory.decodeByteArray(image, 0, image.length);
        }
    }

    private final File directory;
    private final ExecutorService workers = Executors.newFixedThreadPool(3);
    private final ConcurrentHashMap<Tile, Boolean> pending = new ConcurrentHashMap<>();
    private final LruCache<Tile, Long> retryAfter = new LruCache<>(256);
    private final AtomicInteger writes = new AtomicInteger();
    private final Runnable invalidate;
    private volatile long backoffUntil;
    private volatile int viewport;
    private final LruCache<Tile, Bitmap> memory = new LruCache<>(12 * 1024 * 1024) {
        @Override protected int sizeOf(Tile key, Bitmap bitmap) { return bitmap.getAllocationByteCount(); }
    };

    MapTiles(Context context, Runnable invalidate) {
        directory = new File(context.getCacheDir(), "osm-raster");
        this.invalidate = invalidate;
    }

    Bitmap get(Tile tile) { return memory.get(tile); }

    void cancelViewport() { viewport++; }

    void request(Tile tile) {
        if (workers.isShutdown() || get(tile) != null || pending.size() >= 72) return;
        Long retry = retryAfter.get(tile);
        if (retry != null && retry > System.currentTimeMillis()) return;
        if (pending.putIfAbsent(tile, true) != null) return;
        int requestViewport = viewport;
        workers.execute(() -> {
            try {
                if (requestViewport != viewport) return;
                Bitmap image = load(tile);
                if (image != null) memory.put(tile, image);
                else retryAfter.put(tile, System.currentTimeMillis() + 20_000);
            } finally {
                pending.remove(tile);
                invalidate.run();
            }
        });
    }

    private Bitmap load(Tile tile) {
        File entry = new File(directory, tile.cacheKey());
        AtomicFile file = new AtomicFile(entry);
        Cached cached = read(file);
        long now = System.currentTimeMillis();
        Bitmap previous = cached == null ? null : cached.bitmap();
        if (previous == null) cached = null;
        if (cached != null && cached.expires() > now) {
            entry.setLastModified(now);
            return previous;
        }
        if (backoffUntil > now) return previous;

        HttpURLConnection connection = null;
        try {
            connection = (HttpURLConnection) new URL(tile.url()).openConnection();
            connection.setConnectTimeout(5000);
            connection.setReadTimeout(5000);
            connection.setRequestProperty("User-Agent", "GorillaLeadingAndroid/" + BuildConfig.VERSION_NAME + " (com.gorilla.leading)");
            if (cached != null) {
                if (!cached.etag().isEmpty()) connection.setRequestProperty("If-None-Match", cached.etag());
                if (cached.modified() != 0) connection.setIfModifiedSince(cached.modified());
            }
            int status = connection.getResponseCode();
            if (status == 429 || status == 503) {
                backoffUntil = now + 60_000;
                return previous;
            }
            if (status != 200 && status != 304) return previous;
            byte[] bytes;
            if (status == 304) {
                if (cached == null) return null;
                bytes = cached.image();
            } else {
                try (var in = connection.getInputStream()) {
                    bytes = ParkingMemory.readBounded(in, MAX_TILE);
                }
            }

            String control = connection.getHeaderField("Cache-Control");
            control = control == null ? "" : control.toLowerCase(Locale.ROOT);
            long expires = expiration(connection, control, now);
            String etag = connection.getHeaderField("ETag");
            long modified = connection.getLastModified();
            if (status == 304) {
                if (etag == null) etag = cached.etag();
                if (modified == 0) modified = cached.modified();
            }
            Cached refreshed = new Cached(expires, etag == null ? "" : etag, modified, bytes);
            Bitmap result = status == 304 ? previous : refreshed.bitmap();
            if (control.contains("no-store")) file.delete();
            else if (result != null) write(file, refreshed);
            return result;
        } catch (IOException e) {
            return previous;
        } finally {
            if (connection != null) connection.disconnect();
        }
    }

    private static long expiration(HttpURLConnection connection, String control, long now) {
        if (control.contains("no-cache")) return now;
        for (String directive : control.split(",")) {
            String value = directive.trim();
            if (!value.startsWith("max-age=")) continue;
            try {
                long seconds = Long.parseLong(value.substring(8).replace("\"", ""));
                long age = connection.getHeaderFieldInt("Age", 0);
                return now + 1000 * Math.max(0, Math.min(365L * 86400, seconds - age));
            } catch (NumberFormatException ignored) {
                break;
            }
        }
        return connection.getExpiration() == 0 ? now + WEEK : connection.getExpiration();
    }

    private Cached read(AtomicFile file) {
        try (DataInputStream input = new DataInputStream(file.openRead())) {
            long expires = input.readLong();
            String etag = input.readUTF();
            long modified = input.readLong();
            return new Cached(expires, etag, modified, ParkingMemory.readBounded(input, MAX_TILE));
        } catch (IOException e) {
            return null;
        }
    }

    private void write(AtomicFile file, Cached value) {
        FileOutputStream stream = null;
        try {
            stream = file.startWrite();
            DataOutputStream out = new DataOutputStream(stream);
            out.writeLong(value.expires());
            out.writeUTF(value.etag());
            out.writeLong(value.modified());
            out.write(value.image());
            out.flush();
            file.finishWrite(stream);
            if (writes.incrementAndGet() % 32 == 0) trim();
        } catch (IOException e) {
            if (stream != null) file.failWrite(stream);
        }
    }

    private synchronized void trim() {
        File[] files = directory.listFiles(file -> file.isFile() && !file.getName().endsWith(".new"));
        if (files == null) return;
        long total = 0;
        for (File file : files) total += file.length();
        if (total <= CACHE_LIMIT) return;
        Arrays.sort(files, Comparator.comparingLong(File::lastModified));
        for (File file : files) {
            long length = file.length();
            if (file.delete()) total -= length;
            if (total <= CACHE_LIMIT) return;
        }
    }

    @Override public void close() {
        workers.shutdownNow();
        memory.evictAll();
    }
}
