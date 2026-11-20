package com.gorilla.leading;

import android.content.Context;
import android.util.AtomicFile;
import android.util.Base64;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;

final class ParkingMemory {
    static final int MAX_BYTES = 24 * 1024 * 1024;
    static final int MAX_PHOTO_BYTES = 600_000;
    static final int MAX_PHOTOS = 3;
    private static final String FORMAT = "GorillaLeadingAndroidBackup";

    record Point(double latitude, double longitude) {
        boolean valid() {
            return Double.isFinite(latitude) && Math.abs(latitude) <= 90
                && Double.isFinite(longitude) && Math.abs(longitude) <= 180;
        }
    }

    record Entry(String id, Point point, String address, String floor, String bay,
                 long parkedAt, long departedAt, List<String> photos, ParkingFloorLearning.Sample pressure) {
        Entry(String id, Point point, String address, String floor, String bay, long parkedAt, long departedAt, List<String> photos) {
            this(id, point, address, floor, bay, parkedAt, departedAt, photos, null);
        }

        boolean active() { return departedAt == 0; }

        Entry details(String address, String floor, String bay) {
            return new Entry(id, point, address, floor, bay, parkedAt, departedAt, photos, pressure);
        }

        Entry confirmFloor() {
            return pressure == null ? this : new Entry(id, point, address, floor, bay, parkedAt, departedAt, photos,
                new ParkingFloorLearning.Sample(pressure.reference(), pressure.height(), ParkingFloorLearning.floorIndex(floor)));
        }

        Entry leave(long now) {
            return new Entry(id, point, address, floor, bay, parkedAt, Math.max(parkedAt, now), photos, pressure);
        }

        Entry withPhotos(List<String> photos) {
            return new Entry(id, point, address, floor, bay, parkedAt, departedAt, List.copyOf(photos), pressure);
        }

        JSONObject json() throws JSONException {
            JSONObject data = new JSONObject().put("id", id).put("latitude", point.latitude())
                .put("longitude", point.longitude()).put("address", address).put("floor", floor)
                .put("bay", bay).put("parkedAt", parkedAt).put("departedAt", departedAt)
                .put("photos", new JSONArray(photos));
            if (pressure != null) data.put("pressure", new JSONObject().put("reference", pressure.reference())
                .put("height", pressure.height()).put("confirmed", pressure.confirmed()));
            return data;
        }

        static Entry parse(JSONObject json) throws JSONException {
            Point point = new Point(json.getDouble("latitude"), json.getDouble("longitude"));
            String id = json.getString("id"), address = json.getString("address");
            String floor = json.getString("floor"), bay = json.getString("bay");
            long parkedAt = json.getLong("parkedAt"), departedAt = json.getLong("departedAt");
            JSONArray items = json.getJSONArray("photos");
            if (!point.valid() || !UUID.fromString(id).toString().equals(id)
                    || address.length() > 240 || floor.length() > 24 || bay.length() > 40
                    || parkedAt <= 0 || (departedAt != 0 && departedAt < parkedAt)
                    || items.length() > MAX_PHOTOS) {
                throw new JSONException("Invalid parking entry");
            }
            ArrayList<String> photos = new ArrayList<>();
            for (int i = 0; i < items.length(); i++) {
                String encoded = items.getString(i);
                if (encoded.length() > MAX_PHOTO_BYTES * 4 / 3 + 4) {
                    throw new JSONException("Invalid photo");
                }
                byte[] jpeg = Base64.decode(encoded, Base64.NO_WRAP);
                if (jpeg.length < 4 || jpeg.length > MAX_PHOTO_BYTES
                        || jpeg[0] != (byte) 0xff || jpeg[1] != (byte) 0xd8
                        || jpeg[jpeg.length - 2] != (byte) 0xff || jpeg[jpeg.length - 1] != (byte) 0xd9) {
                    throw new JSONException("Invalid JPEG");
                }
                photos.add(encoded);
            }
            JSONObject sample = json.optJSONObject("pressure");
            ParkingFloorLearning.Sample pressure = sample == null ? null : new ParkingFloorLearning.Sample(
                sample.getInt("reference"), sample.getDouble("height"), sample.has("confirmed") ? sample.getInt("confirmed") : null);
            if (pressure != null && !pressure.valid()) throw new JSONException("Invalid parking pressure sample");
            return new Entry(id, point, address, floor, bay, parkedAt, departedAt, List.copyOf(photos), pressure);
        }
    }

    record Snapshot(List<Entry> entries, String theme, String language, List<ParkingArea> areas) {
        Snapshot {
            entries = List.copyOf(entries);
            areas = List.copyOf(areas);
        }
        Snapshot(List<Entry> entries, String theme, String language) {
            this(entries, theme, language, ParkingArea.reconcile(List.of(), entries));
        }
    }

    private static ParkingMemory shared;
    private final AtomicFile file;
    private volatile Snapshot state = new Snapshot(List.of(), "system", "system");
    private volatile boolean unreadable;

    static synchronized ParkingMemory shared(Context context) {
        if (shared == null) shared = new ParkingMemory(context.getApplicationContext());
        return shared;
    }

    ParkingMemory(Context context) {
        file = new AtomicFile(new File(context.getNoBackupFilesDir(), "driving-memory.json"));
        try (InputStream in = file.openRead()) {
            state = parse(readBounded(in, MAX_BYTES));
        } catch (java.io.FileNotFoundException e) {
            unreadable = file.getBaseFile().exists();
        } catch (IOException | JSONException | IllegalArgumentException e) {
            unreadable = true;
        }
    }

    Snapshot snapshot() { return state; }
    boolean unreadable() { return unreadable; }

    Entry find(String id) {
        return state.entries().stream().filter(entry -> entry.id().equals(id)).findFirst().orElse(null);
    }

    Entry active() {
        return state.entries().stream().filter(Entry::active).findFirst().orElse(null);
    }

    ParkingArea areaFor(String entryId) {
        return state.areas().stream().filter(area -> area.members().contains(entryId)).findFirst().orElse(null);
    }

    synchronized void editArea(String id, String name, List<Point> boundary) throws IOException {
        if (name.length() > 240 || (!boundary.isEmpty() && !ParkingArea.valid(boundary))) throw new IOException("Invalid parking area");
        List<ParkingArea> updated = new ArrayList<>(state.areas());
        for (int i = 0; i < updated.size(); i++) {
            ParkingArea area = updated.get(i);
            if (!area.id().equals(id)) continue;
            updated.set(i, area.edit(name, boundary));
            save(new Snapshot(state.entries(), state.theme(), state.language(), ParkingArea.reconcile(updated, state.entries())), false);
            return;
        }
        throw new IOException("Unknown parking area");
    }

    synchronized Entry park(Point point, String address, String floor, String bay) throws IOException {
        return park(point, address, floor, bay, null);
    }

    synchronized Entry park(Point point, String address, String floor, String bay, ParkingFloorLearning.Sample pressure) throws IOException {
        long now = System.currentTimeMillis();
        Entry entry = new Entry(UUID.randomUUID().toString(), point, address, floor, bay, now, 0, List.of(), pressure);
        ArrayList<Entry> records = new ArrayList<>();
        records.add(entry);
        for (Entry older : state.entries()) records.add(older.active() ? older.leave(now) : older);
        saveRecords(records);
        return entry;
    }

    synchronized void update(Entry entry) throws IOException {
        ArrayList<Entry> records = new ArrayList<>(state.entries());
        for (int i = 0; i < records.size(); i++) {
            if (records.get(i).id().equals(entry.id())) {
                records.set(i, entry);
                saveRecords(records);
                return;
            }
        }
        throw new IOException("Unknown parking entry");
    }

    synchronized void remove(String id) throws IOException {
        List<Entry> records = state.entries().stream().filter(entry -> !entry.id().equals(id)).toList();
        saveRecords(records);
    }

    synchronized void preferences(String theme, String language) throws IOException {
        save(new Snapshot(state.entries(), theme, language, state.areas()), false);
    }

    private void saveRecords(List<Entry> entries) throws IOException {
        save(new Snapshot(entries, state.theme(), state.language(), ParkingArea.reconcile(state.areas(), entries)), false);
    }

    synchronized void restore(Snapshot snapshot) throws IOException {
        save(snapshot, true);
    }

    private void save(Snapshot snapshot, boolean restoring) throws IOException {
        if (unreadable && !restoring) throw new IOException("Parking memory needs recovery");
        byte[] bytes = serialize(snapshot);
        FileOutputStream out = file.startWrite();
        try {
            out.write(bytes);
            out.getFD().sync();
            file.finishWrite(out);
            state = snapshot;
            unreadable = false;
        } catch (IOException | RuntimeException e) {
            file.failWrite(out);
            throw e;
        }
    }

    static byte[] readBounded(InputStream in, int limit) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int count;
        while ((count = in.read(buffer)) != -1) {
            if (out.size() > limit - count) throw new IOException("File too large");
            out.write(buffer, 0, count);
        }
        return out.toByteArray();
    }

    static byte[] exportBackup(Snapshot snapshot) throws IOException {
        byte[] data = serialize(snapshot);
        try {
            return new JSONObject().put("format", FORMAT).put("version", 1)
                .put("payload", Base64.encodeToString(data, Base64.NO_WRAP))
                .put("sha256", Base64.encodeToString(digest(data), Base64.NO_WRAP))
                .toString().getBytes(StandardCharsets.UTF_8);
        } catch (JSONException e) {
            throw new IOException(e);
        }
    }

    static Snapshot importBackup(InputStream input) throws IOException {
        byte[] bytes = readBounded(input, MAX_BYTES * 4 / 3 + 4096);
        try {
            JSONObject backup = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
            if (!FORMAT.equals(backup.getString("format")) || backup.getInt("version") != 1) {
                throw new IOException("Unsupported backup format");
            }
            byte[] data = Base64.decode(backup.getString("payload"), Base64.NO_WRAP);
            byte[] sha = Base64.decode(backup.getString("sha256"), Base64.NO_WRAP);
            if (data.length > MAX_BYTES || !MessageDigest.isEqual(sha, digest(data))) {
                throw new IOException("Damaged backup");
            }
            return parse(data);
        } catch (JSONException | IllegalArgumentException e) {
            throw new IOException("Invalid backup", e);
        }
    }

    static byte[] digest(byte[] data) {
        try {
            return MessageDigest.getInstance("SHA-256").digest(data);
        } catch (NoSuchAlgorithmException e) {
            throw new AssertionError(e);
        }
    }

    static byte[] serialize(Snapshot snapshot) throws IOException {
        try {
            JSONArray entries = new JSONArray();
            for (Entry entry : snapshot.entries()) entries.put(entry.json());
            JSONArray areas = new JSONArray();
            for (ParkingArea area : snapshot.areas()) areas.put(area.json());
            byte[] data = new JSONObject().put("version", 1).put("entries", entries)
                .put("theme", snapshot.theme()).put("language", snapshot.language()).put("areas", areas)
                .toString().getBytes(StandardCharsets.UTF_8);
            if (data.length > MAX_BYTES) throw new IOException("Parking memory is full");
            return data;
        } catch (JSONException e) {
            throw new IOException(e);
        }
    }

    static Snapshot parse(byte[] data) throws JSONException {
        JSONObject document = new JSONObject(new String(data, StandardCharsets.UTF_8));
        if (document.getInt("version") != 1) throw new JSONException("Unsupported memory version");
        String theme = document.getString("theme"), language = document.getString("language");
        if (!List.of("system", "light", "dark").contains(theme)
                || !SwiftStrings.LANGUAGES.containsKey(language)) {
            throw new JSONException("Unknown preference");
        }
        JSONArray items = document.getJSONArray("entries");
        ArrayList<Entry> entries = new ArrayList<>();
        HashSet<String> ids = new HashSet<>();
        boolean hasActive = false;
        for (int i = 0; i < items.length(); i++) {
            Entry entry = Entry.parse(items.getJSONObject(i));
            if (!ids.add(entry.id()) || (hasActive && entry.active())) throw new JSONException("Duplicate parking entry");
            hasActive |= entry.active();
            entries.add(entry);
        }
        JSONArray storedAreas = document.optJSONArray("areas");
        if (storedAreas == null) return new Snapshot(entries, theme, language);
        List<ParkingArea> areas = new ArrayList<>();
        HashSet<String> areaIds = new HashSet<>(), assigned = new HashSet<>();
        for (int i = 0; i < storedAreas.length(); i++) {
            ParkingArea area = ParkingArea.parse(storedAreas.getJSONObject(i));
            if (!areaIds.add(area.id()) || !ids.containsAll(area.members()) || area.members().stream().anyMatch(member -> !assigned.add(member))) {
                throw new JSONException("Duplicate or missing parking area member");
            }
            areas.add(area);
        }
        return new Snapshot(entries, theme, language, ParkingArea.reconcile(areas, entries));
    }
}
