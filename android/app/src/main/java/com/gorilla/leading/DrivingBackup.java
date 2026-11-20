package com.gorilla.leading;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.AtomicFile;
import android.util.Base64;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

final class DrivingBackup {
    private static final String FORMAT = "GorillaLeadingAndroidBackup";
    private static final int MAX_FILE = 50 * 1024 * 1024;
    private static final Set<String> FLAGS = Set.of("recordTrips", "recordVisits", "mph", "hideSpeed", "smoothSpeed",
        "parallax", "fMode", "cameraAlerts", "cameraSpeech", "autoParking", "haptics", "effects", "autoPrediction", "parkingReminders", "cameraSound", "highFrequencyTracking", "softMapTracking");
    private static final Set<String> INTEGERS = Set.of("tripDays", "visitRadius", "visitMinutes", "floorConvention", "orbPreset", "headingMode", "mapMode");
    private static final Set<String> STRINGS = Set.of("acHost", "performance", "floorReference", "colorGroup", "parkingColor", "routeColor", "cameraLanguage");

    record Payload(ParkingMemory.Snapshot memory, JourneyStore.Archive archive, Map<String, Object> options) {}

    static byte[] create(ParkingMemory memory, JourneyStore journeys) throws IOException, JSONException {
        Map<String, Object> options = new LinkedHashMap<>();
        for (var item : journeys.options().getAll().entrySet()) {
            if (FLAGS.contains(item.getKey()) || INTEGERS.contains(item.getKey()) || STRINGS.contains(item.getKey())) {
                options.put(item.getKey(), item.getValue());
            }
        }
        return encode(new Payload(memory.snapshot(), journeys.archive(), options));
    }

    private static byte[] encode(Payload snapshot) throws IOException, JSONException {
        if (snapshot.archive == null) return ParkingMemory.exportBackup(snapshot.memory);
        JSONObject document = new JSONObject()
            .put("memory", new JSONObject(new String(ParkingMemory.serialize(snapshot.memory), StandardCharsets.UTF_8)))
            .put("trips", trips(snapshot.archive.trips())).put("visits", visits(snapshot.archive.visits()))
            .put("destinations", places(snapshot.archive.places())).put("options", new JSONObject(snapshot.options));
        byte[] payload = document.toString().getBytes(StandardCharsets.UTF_8);
        if (payload.length > MAX_FILE * 3 / 4 - 4096) throw new IOException("Backup exceeds device limit");
        return bytes(new JSONObject().put("format", FORMAT).put("version", 2)
            .put("payload", Base64.encodeToString(payload, Base64.NO_WRAP))
            .put("sha256", Base64.encodeToString(ParkingMemory.digest(payload), Base64.NO_WRAP)));
    }

    static Payload read(InputStream stream) throws IOException, JSONException {
        byte[] data = ParkingMemory.readBounded(stream, MAX_FILE);
        if (BinaryPlist.matches(data) || (data.length > 5 && data[0] == '<')) return ios(data);
        JSONObject envelope = new JSONObject(new String(data, StandardCharsets.UTF_8));
        if (!FORMAT.equals(envelope.optString("format"))) throw new IOException("Unknown backup format");
        int version = envelope.getInt("version");
        if (version == 1) return new Payload(ParkingMemory.importBackup(new ByteArrayInputStream(data)), null, Map.of());
        if (version != 2) throw new IOException("Unknown backup version");
        byte[] payload = Base64.decode(envelope.getString("payload"), Base64.NO_WRAP);
        byte[] digest = Base64.decode(envelope.getString("sha256"), Base64.NO_WRAP);
        if (!MessageDigest.isEqual(digest, ParkingMemory.digest(payload))) throw new IOException("Backup checksum mismatch");
        JSONObject body = new JSONObject(new String(payload, StandardCharsets.UTF_8));
        ParkingMemory.Snapshot memory = ParkingMemory.parse(bytes(body.getJSONObject("memory")));
        JourneyStore.Archive archive = new JourneyStore.Archive(readTrips(body.getJSONArray("trips"), false),
            readVisits(body.getJSONArray("visits"), false), readPlaces(body.getJSONArray("destinations")));
        return new Payload(memory, archive, options(body.getJSONObject("options")));
    }

    static boolean pending(Context context) { return pendingFile(context).getBaseFile().exists(); }

    static boolean recover(Context context, ParkingMemory memory, JourneyStore journeys) throws IOException, JSONException {
        AtomicFile journal = pendingFile(context);
        if (!journal.getBaseFile().exists()) return false;
        Payload snapshot;
        try (InputStream stream = journal.openRead()) { snapshot = read(stream); }
        applyData(snapshot, memory, journeys);
        journal.delete();
        return true;
    }

    static void restore(Context context, Payload snapshot, ParkingMemory memory, JourneyStore journeys) throws IOException, JSONException {
        AtomicFile journal = pendingFile(context);
        FileOutputStream out = journal.startWrite();
        try {
            out.write(encode(snapshot));
            out.getFD().sync();
            journal.finishWrite(out);
        } catch (IOException | RuntimeException | JSONException e) {
            journal.failWrite(out);
            throw e;
        }
        applyData(snapshot, memory, journeys);
        journal.delete();
    }

    private static void applyData(Payload snapshot, ParkingMemory memory, JourneyStore journeys) throws IOException {
        memory.restore(snapshot.memory);
        if (snapshot.archive == null) return;
        journeys.replace(snapshot.archive);
        SharedPreferences.Editor edit = journeys.options().edit();
        for (String key : FLAGS) edit.remove(key);
        for (String key : INTEGERS) edit.remove(key);
        for (String key : STRINGS) edit.remove(key);
        for (var entry : snapshot.options.entrySet()) {
            Object value = entry.getValue();
            if (value instanceof Boolean bool) edit.putBoolean(entry.getKey(), bool);
            if (value instanceof Integer number) edit.putInt(entry.getKey(), number);
            if (value instanceof String text) edit.putString(entry.getKey(), text);
        }
        if (!edit.commit()) throw new IOException("Could not persist restored preferences");
    }

    private static AtomicFile pendingFile(Context context) {
        return new AtomicFile(new File(context.getNoBackupFilesDir(), "driving-restore-pending.json"));
    }

    private static byte[] bytes(JSONObject object) { return object.toString().getBytes(StandardCharsets.UTF_8); }

    private static Map<String, Object> options(JSONObject json) throws JSONException {
        Map<String, Object> result = new LinkedHashMap<>();
        for (String key : FLAGS) if (json.has(key)) result.put(key, json.getBoolean(key));
        for (String key : INTEGERS) if (json.has(key)) {
            int number = json.getInt(key);
            int max = switch (key) {
                case "visitRadius" -> 500;
                case "tripDays" -> 365;
                case "visitMinutes" -> 60;
                case "floorConvention", "mapMode", "headingMode" -> 2;
                default -> 20;
            };
            if (number < 0 || number > max) throw new JSONException("Invalid setting " + key);
            result.put(key, number);
        }
        for (String key : STRINGS) if (json.has(key)) result.put(key, limited(json.getString(key), key.equals("performance") ? 16_000 : 512));
        return Map.copyOf(result);
    }

    private static JSONArray trips(List<JourneyStore.Trip> trips) throws JSONException {
        JSONArray items = new JSONArray();
        for (var trip : trips) {
            JSONArray fixes = new JSONArray();
            for (var fix : trip.fixes()) {
                JSONObject value = point(fix.point()).put("time", fix.time()).put("accuracy", fix.accuracy());
                if (Double.isFinite(fix.speed())) value.put("speedKmh", fix.speed());
                if (Double.isFinite(fix.altitude())) value.put("altitude", fix.altitude());
                fixes.put(value);
            }
            items.put(new JSONObject().put("id", trip.id()).put("originName", trip.origin())
                .put("destinationName", trip.destination()).put("points", fixes));
        }
        return items;
    }

    private static JSONArray visits(List<JourneyStore.Visit> visits) throws JSONException {
        JSONArray rows = new JSONArray();
        for (var visit : visits) rows.put(point(visit.point()).put("id", visit.id()).put("arrivalDate", visit.arrival())
            .put("departureDate", visit.departure()).put("address", visit.name()).put("isAutomotive", visit.driving()));
        return rows;
    }

    private static JSONArray places(List<JourneyStore.Place> places) throws JSONException {
        JSONArray rows = new JSONArray();
        for (var place : places) rows.put(point(place.point()).put("id", place.id()).put("name", place.name()));
        return rows;
    }

    private static JSONObject point(ParkingMemory.Point point) throws JSONException {
        return new JSONObject().put("latitude", point.latitude()).put("longitude", point.longitude());
    }

    private static ParkingMemory.Point readPoint(JSONObject json) throws JSONException {
        var point = new ParkingMemory.Point(json.getDouble("latitude"), json.getDouble("longitude"));
        if (!point.valid()) throw new JSONException("Invalid location");
        return point;
    }

    private static List<JourneyStore.Trip> readTrips(JSONArray array, boolean ios) throws JSONException {
        if (array.length() > 300) throw new JSONException("Too many trips");
        List<JourneyStore.Trip> result = new ArrayList<>();
        Set<String> ids = new HashSet<>();
        int total = 0;
        for (int i = 0; i < array.length(); i++) {
            JSONObject row = array.getJSONObject(i);
            String id = id(row, ids);
            JSONArray points = row.getJSONArray("points");
            total += points.length();
            if (points.length() > JourneyStore.MAX_FIXES || total > 160_000) throw new JSONException("Too many GPS samples");
            ArrayList<JourneyStore.Fix> fixes = new ArrayList<>();
            long prior = 0;
            for (int j = 0; j < points.length(); j++) {
                JSONObject fix = points.getJSONObject(j);
                long timestamp = time(fix.getDouble("time"), ios);
                var value = new JourneyStore.Fix(timestamp, readPoint(fix), fix.optDouble("speedKmh"),
                    fix.getDouble("accuracy"), fix.optDouble("altitude"));
                if (!value.valid() || prior >= timestamp) throw new JSONException("Invalid GPS history");
                prior = timestamp;
                fixes.add(value);
            }
            if (fixes.size() >= 3) result.add(new JourneyStore.Trip(id, List.copyOf(fixes),
                limited(row.optString("originName", ""), 512), limited(row.optString("destinationName", ""), 512)));
        }
        return List.copyOf(result);
    }

    private static List<JourneyStore.Visit> readVisits(JSONArray array, boolean ios) throws JSONException {
        if (array.length() > 800) throw new JSONException("Too many visits");
        List<JourneyStore.Visit> result = new ArrayList<>();
        Set<String> ids = new HashSet<>();
        for (int i = 0; i < array.length(); i++) {
            JSONObject row = array.getJSONObject(i);
            long start = time(row.getDouble("arrivalDate"), ios);
            double raw = row.optDouble("departureDate", 0);
            long end = raw == 0 ? 0 : time(raw, ios);
            if (end != 0 && end < start) throw new JSONException("Invalid visit time");
            result.add(new JourneyStore.Visit(id(row, ids), start, end, readPoint(row),
                limited(row.optString("address", ""), 512), row.optBoolean("isAutomotive", true)));
        }
        return List.copyOf(result);
    }

    private static List<JourneyStore.Place> readPlaces(JSONArray array) throws JSONException {
        if (array.length() > 200) throw new JSONException("Too many destinations");
        List<JourneyStore.Place> result = new ArrayList<>();
        Set<String> ids = new HashSet<>();
        for (int i = 0; i < array.length(); i++) {
            JSONObject row = array.getJSONObject(i);
            result.add(new JourneyStore.Place(id(row, ids), readPoint(row), limited(row.getString("name"), 200)));
        }
        return List.copyOf(result);
    }

    private static String id(JSONObject value, Set<String> seen) throws JSONException {
        try {
            String id = UUID.fromString(value.getString("id")).toString();
            if (!seen.add(id)) throw new JSONException("Duplicate record ID");
            return id;
        } catch (IllegalArgumentException error) { throw new JSONException("Invalid record ID"); }
    }

    private static long time(double raw, boolean ios) throws JSONException {
        double epoch = ios ? raw * 1000 + BinaryPlist.COCOA_EPOCH_MILLIS : raw;
        if (!Double.isFinite(epoch) || epoch <= 0 || epoch > 32_503_680_000_000L) throw new JSONException("Invalid backup date");
        return Math.round(epoch);
    }

    private static String limited(String string, int size) {
        return string.length() <= size ? string : string.substring(0, size);
    }

    static byte[] createIos(ParkingMemory memory, JourneyStore journeys) throws IOException, JSONException {
        ParkingMemory.Snapshot snapshot = memory.snapshot();
        JourneyStore.Archive archive = journeys.archive();
        if (archive.trips().size() > 100 || archive.trips().stream().anyMatch(trip -> trip.fixes().size() > 14_400)
                || archive.trips().stream().mapToLong(trip -> trip.fixes().size()).sum() > 60_000) {
            throw new IOException("Trip history exceeds the iOS backup limit");
        }
        Map<String, Object> standard = new LinkedHashMap<>(), shared = new LinkedHashMap<>();
        standard.put("appearanceMode", snapshot.theme().equals("dark") ? 1 : snapshot.theme().equals("light") ? 2 : 0);
        standard.put("speedUnit", journeys.options().getBoolean("mph", false) ? "mph" : "kmh");
        standard.put("tripReplayEnabled", journeys.options().getBoolean("recordTrips", true));
        standard.put("tripReplayRetentionDays", journeys.options().getInt("tripDays", 30));
        standard.put("visitMinimumNewMinutes", journeys.options().getInt("visitMinutes", 10));
        standard.put("visitMatchRadiusMeters", journeys.options().getInt("visitRadius", 100));
        standard.put("speedNumberHidden", journeys.options().getBoolean("hideSpeed", false));
        standard.put("speedParallaxEnabled", journeys.options().getBoolean("parallax", true));
        standard.put("kalmanSmoothingEnabled", journeys.options().getBoolean("smoothSpeed", true));
        standard.put("highFrequencyTracking", journeys.options().getBoolean("highFrequencyTracking", false));
        standard.put("mapTrackingAnimation", journeys.options().getBoolean("softMapTracking", false) ? 1 : 0);
        standard.put("trafficCameraEnabled", journeys.options().getBoolean("cameraAlerts", false));
        standard.put("trafficCameraSound", journeys.options().getBoolean("cameraSound", true));

        JSONArray visits = new JSONArray();
        for (JourneyStore.Visit visit : archive.visits()) {
            JSONObject json = point(visit.point()).put("id", visit.id()).put("address", visit.name())
                .put("arrivalDate", swiftTime(visit.arrival())).put("transportType", visit.driving() ? "automotive" : "unknown")
                .put("isAutomotive", visit.driving()).put("transportManuallySet", false);
            if (visit.departure() > 0) json.put("departureDate", swiftTime(visit.departure()));
            visits.put(json);
        }
        JSONArray places = places(archive.places());
        for (int i = 0; i < places.length(); i++) places.getJSONObject(i).put("colorHex", "0098FF");
        standard.put("visit_records", bytes(visits));
        standard.put("saved_destinations", bytes(places));
        JSONArray trips = new JSONArray();
        for (JourneyStore.Trip trip : archive.trips()) {
            JSONArray fixes = new JSONArray();
            JourneyStore.Fix previous = null;
            for (JourneyStore.Fix fix : trip.fixes()) {
                JSONObject json = point(fix.point()).put("time", swiftTime(fix.time())).put("accuracy", fix.accuracy())
                    .put("breakBefore", previous != null && !previous.connects(fix)).put("driving", fix.speed() >= 12);
                if (Double.isFinite(fix.speed())) json.put("speedKmh", fix.speed());
                if (Double.isFinite(fix.altitude())) json.put("altitude", fix.altitude());
                fixes.put(json);
                previous = fix;
            }
            trips.put(new JSONObject().put("id", trip.id()).put("points", fixes).put("events", new JSONArray())
                .put("originName", trip.origin()).put("destinationName", trip.destination()).put("finished", true));
        }
        standard.put("trip_replays_v1", bytes(new JSONObject().put("version", 1).put("trips", trips)));

        JSONArray lots = new JSONArray();
        Map<String, JSONObject> parkingPoints = new LinkedHashMap<>();
        for (ParkingMemory.Entry entry : snapshot.entries()) {
            double created = swiftTime(entry.parkedAt());
            JSONObject value = point(entry.point()).put("id", entry.id()).put("address", entry.address()).put("createdAt", created)
                .put("isAutomotive", true).put("isManualEntry", true);
            if (!entry.floor().isBlank()) {
                value.put("llmFloorText", entry.floor());
                Integer floor = ParkingFloorLearning.floorIndex(entry.floor());
                if (floor != null) {
                    if (entry.pressure() == null || entry.pressure().confirmed() != null) value.put("manualFloorIndex", floor).put("floorConfirmedByUser", true);
                    else value.put("predictedFloorIndex", floor).put("floorConfirmedByUser", false);
                }
            }
            if (entry.pressure() != null) {
                value.put("barometerAltitudeDeltaMeters", entry.pressure().height())
                    .put("barometerReferenceFloorIndex", entry.pressure().reference())
                    .put("barometerCalibrationEligible", entry.pressure().confirmed() != null);
            }
            if (!entry.bay().isBlank()) value.put("llmSpotNumber", entry.bay());
            parkingPoints.put(entry.id(), value);
        }
        for (ParkingArea area : snapshot.areas()) {
            JSONArray members = new JSONArray(), boundary = new JSONArray();
            for (String member : area.members()) members.put(parkingPoints.get(member));
            for (ParkingMemory.Point vertex : area.boundary()) {
                String seed = area.id() + ":vertex:" + boundary.length();
                boundary.put(point(vertex).put("id", UUID.nameUUIDFromBytes(seed.getBytes(StandardCharsets.UTF_8)).toString()));
            }
            double created = swiftTime(area.createdAt());
            JSONObject lot = new JSONObject().put("id", area.id()).put("name", area.name())
                .put("centerLatitude", area.center().latitude()).put("centerLongitude", area.center().longitude())
                .put("radiusMeters", area.radius()).put("createdAt", created).put("updatedAt", created)
                .put("nameSetByUser", area.named()).put("points", members);
            if (boundary.length() > 0) lot.put("boundaryVertices", boundary);
            lots.put(lot);
        }
        shared.put("parking_floor_store_v1", bytes(lots));
        shared.put("parkingFloorMode", 1);
        ParkingMemory.Entry active = snapshot.entries().stream().filter(ParkingMemory.Entry::active).findFirst().orElse(null);
        shared.put("timerRunning", active != null);
        shared.put("hasDeparted", active == null);
        if (active != null) {
            shared.put("parkingStartTime", Instant.ofEpochMilli(active.parkedAt()));
            shared.put("parkingEntryTime", Instant.ofEpochMilli(active.parkedAt()));
        }
        Map<String, byte[]> photos = new LinkedHashMap<>();
        JSONArray metadata = new JSONArray();
        if (active != null) for (String encoded : active.photos()) {
            String id = UUID.randomUUID().toString();
            String name = id + ".jpg";
            photos.put(name, Base64.decode(encoded, Base64.NO_WRAP));
            metadata.put(new JSONObject().put("id", id).put("fileName", name).put("createdAt", swiftTime(active.parkedAt()))
                .put("rotation", 0).put("offsetX", 0).put("offsetY", 0));
        }
        standard.put("parking_photos_list", bytes(metadata));
        byte[] payload = XmlPlist.write(Map.of("format", "GorillaLeadingBackup", "version", 1,
            "createdAt", Instant.now(), "appVersion", BuildConfig.VERSION_NAME,
            "standard", XmlPlist.write(standard), "shared", XmlPlist.write(shared), "photos", photos));
        byte[] envelope = XmlPlist.write(Map.of("payload", payload, "digest", ParkingMemory.digest(payload)));
        if (envelope.length > MAX_FILE) throw new IOException("Backup exceeds device limit");
        return envelope;
    }

    private static byte[] bytes(JSONArray array) { return array.toString().getBytes(StandardCharsets.UTF_8); }
    private static double swiftTime(long unix) { return (unix - BinaryPlist.COCOA_EPOCH_MILLIS) / 1000.0; }
    private static Map<String, Object> plist(byte[] data) throws IOException {
        return BinaryPlist.matches(data) ? BinaryPlist.read(data) : XmlPlist.read(data);
    }

    private static Payload ios(byte[] input) throws IOException, JSONException {
        Map<String, Object> envelope = plist(input);
        byte[] payload = data(envelope, "payload");
        if (!MessageDigest.isEqual(data(envelope, "digest"), ParkingMemory.digest(payload))) throw new IOException("iOS checksum mismatch");
        Map<String, Object> values = plist(payload);
        if (!"GorillaLeadingBackup".equals(values.get("format")) || !Long.valueOf(1).equals(values.get("version"))) {
            throw new IOException("Unsupported iOS backup");
        }
        var standard = plist(data(values, "standard"));
        var shared = plist(data(values, "shared"));
        Map<?, ?> files = values.get("photos") instanceof Map<?, ?> dictionary ? dictionary : Map.of();
        if (files.size() > 3) throw new IOException("Invalid iOS photo count");
        ParkingMemory.Snapshot memory = iosParking(standard, shared, files);
        List<JourneyStore.Trip> trips = List.of();
        if (standard.get("trip_replays_v1") instanceof byte[] replay) {
            JSONObject archive = new JSONObject(new String(replay, StandardCharsets.UTF_8));
            if (archive.getInt("version") != 1) throw new IOException("Unsupported Swift trip archive");
            trips = readTrips(archive.getJSONArray("trips"), true);
        }
        var history = new JourneyStore.Archive(trips, readVisits(array(standard, "visit_records"), true),
            readPlaces(array(standard, "saved_destinations")));
        Map<String, Object> options = new LinkedHashMap<>();
        mapOption(standard, "tripReplayEnabled", options, "recordTrips");
        mapOption(standard, "tripReplayRetentionDays", options, "tripDays");
        mapOption(standard, "visitMinimumNewMinutes", options, "visitMinutes");
        mapOption(standard, "visitMatchRadiusMeters", options, "visitRadius");
        mapOption(standard, "speedNumberHidden", options, "hideSpeed");
        mapOption(standard, "speedParallaxEnabled", options, "parallax");
        mapOption(standard, "kalmanSmoothingEnabled", options, "smoothSpeed");
        mapOption(standard, "highFrequencyTracking", options, "highFrequencyTracking");
        if (standard.get("mapTrackingAnimation") instanceof Number mode) options.put("softMapTracking", mode.intValue() == 1);
        mapOption(standard, "trafficCameraEnabled", options, "cameraAlerts");
        mapOption(standard, "trafficCameraSound", options, "cameraSpeech");
        mapOption(standard, "floorConvention", options, "floorConvention");
        options.put("mph", "mph".equals(standard.get("speedUnit")));
        return new Payload(memory, history, options(new JSONObject(options)));
    }

    private static void mapOption(Map<String, Object> source, String from, Map<String, Object> target, String to) {
        Object value = source.get(from);
        if (value != null) target.put(to, value);
    }

    private static ParkingMemory.Snapshot iosParking(Map<String, Object> standard, Map<String, Object> shared,
                                                     Map<?, ?> files) throws IOException, JSONException {
        JSONArray lots = array(shared, "parking_floor_store_v1");
        List<ParkingMemory.Entry> entries = new ArrayList<>();
        List<ParkingArea> areas = new ArrayList<>();
        Set<String> ids = new HashSet<>(), areaIds = new HashSet<>();
        boolean parked = bool(shared.get("timerRunning")) && !bool(shared.get("hasDeparted")) && !bool(shared.get("manualDeparted"));
        long departed = shared.get("parkingDepartureTime") instanceof Instant at ? at.toEpochMilli() : 0;
        for (int i = 0; i < lots.length(); i++) {
            JSONObject lot = lots.getJSONObject(i);
            JSONArray points = lot.getJSONArray("points");
            List<String> members = new ArrayList<>();
            if ((long) points.length() + entries.size() > 15_000) throw new IOException("Too many parking records");
            for (int j = 0; j < points.length(); j++) {
                JSONObject point = points.getJSONObject(j);
                long at = time(point.getDouble("createdAt"), true);
                int floor = point.optInt("manualFloorIndex", point.optInt("predictedFloorIndex",
                    lot.optInt("fixedFloorIndex", Integer.MIN_VALUE)));
                String floorText = point.optString("llmFloorText", "");
                if (floorText.isBlank() && floor != Integer.MIN_VALUE) floorText = floor < 0 ? "B" + -floor : floor == 0 ? "G" : floor + "F";
                String name = point.optString("address", lot.optString("name", ""));
                String member = id(point, ids);
                members.add(member);
                ParkingFloorLearning.Sample pressure = null;
                if (point.has("barometerAltitudeDeltaMeters")) {
                    var sample = new ParkingFloorLearning.Sample(point.optInt("barometerReferenceFloorIndex", 0),
                        point.optDouble("barometerAltitudeDeltaMeters"),
                        point.optBoolean("barometerCalibrationEligible") && point.has("manualFloorIndex")
                            ? point.getInt("manualFloorIndex") : null);
                    if (sample.valid()) pressure = sample;
                }
                entries.add(new ParkingMemory.Entry(member, readPoint(point), limited(name, 240),
                    limited(floorText, 24), limited(point.optString("llmSpotNumber", ""), 40), at,
                    Math.max(at, departed), List.of(), pressure));
            }
            var center = new ParkingMemory.Point(lot.getDouble("centerLatitude"), lot.getDouble("centerLongitude"));
            if (!center.valid()) throw new IOException("Invalid parking lot coordinate");
            areas.add(new ParkingArea(id(lot, areaIds), limited(lot.optString("name", ""), 240), center,
                Math.max(1, Math.min(100_000, lot.getDouble("radiusMeters"))), time(lot.getDouble("createdAt"), true),
                lot.optBoolean("nameSetByUser"), ParkingArea.vertices(lot.optJSONArray("boundaryVertices")), members));
        }
        entries.sort(Comparator.comparingLong(ParkingMemory.Entry::parkedAt).reversed());
        JSONArray metadata = array(standard, "parking_photos_list");
        if (metadata.length() != files.size()) throw new IOException("Missing iOS photo data");
        List<String> photos = new ArrayList<>();
        HashSet<String> used = new HashSet<>();
        for (int i = 0; i < metadata.length(); i++) {
            String name = metadata.getJSONObject(i).getString("fileName");
            if (!name.matches("(?i)[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}\\.jpg")
                    || !used.add(name) || !(files.get(name) instanceof byte[] data)) {
                throw new IOException("Invalid iOS photo reference");
            }
            photos.add(jpeg(data));
        }
        if (!entries.isEmpty()) {
            ParkingMemory.Entry recent = entries.get(0);
            entries.set(0, new ParkingMemory.Entry(recent.id(), recent.point(), recent.address(), recent.floor(),
                recent.bay(), recent.parkedAt(), parked ? 0 : recent.departedAt(), List.copyOf(photos), recent.pressure()));
        } else if (!photos.isEmpty()) throw new IOException("Photos have no parking record");
        int mode = standard.get("appearanceMode") instanceof Number n ? n.intValue() : 0;
        return new ParkingMemory.Snapshot(entries, mode == 1 ? "dark" : mode == 2 ? "light" : "system", "system",
            ParkingArea.reconcile(areas, entries));
    }

    private static String jpeg(byte[] original) throws IOException {
        BitmapFactory.Options bounds = new BitmapFactory.Options();
        bounds.inJustDecodeBounds = true;
        BitmapFactory.decodeByteArray(original, 0, original.length, bounds);
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw new IOException("Invalid parking photo");
        if (original.length <= ParkingMemory.MAX_PHOTO_BYTES && bounds.outWidth <= 1280 && bounds.outHeight <= 1280
                && original[0] == (byte) 0xff && original[1] == (byte) 0xd8) return Base64.encodeToString(original, Base64.NO_WRAP);
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inSampleSize = 1;
        while (Math.max(bounds.outWidth, bounds.outHeight) / options.inSampleSize > 2200) options.inSampleSize *= 2;
        Bitmap image = BitmapFactory.decodeByteArray(original, 0, original.length, options);
        if (image == null) throw new IOException("Invalid parking photo");
        double scale = Math.min(1, 1280.0 / Math.max(image.getWidth(), image.getHeight()));
        if (scale < 1) {
            Bitmap resized = Bitmap.createScaledBitmap(image, Math.max(1, (int) (image.getWidth() * scale)),
                Math.max(1, (int) (image.getHeight() * scale)), true);
            if (resized != image) image.recycle();
            image = resized;
        }
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            for (int quality : new int[]{86, 70, 55, 35}) {
                out.reset();
                image.compress(Bitmap.CompressFormat.JPEG, quality, out);
                if (out.size() <= ParkingMemory.MAX_PHOTO_BYTES) return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
            }
            throw new IOException("Parking photo too large");
        } finally { image.recycle(); }
    }

    private static boolean bool(Object value) { return Boolean.TRUE.equals(value) || value instanceof Number n && n.intValue() != 0; }

    private static byte[] data(Map<String, Object> values, String key) throws IOException {
        if (!(values.get(key) instanceof byte[] bytes)) throw new IOException("Missing " + key);
        return bytes;
    }

    private static JSONArray array(Map<String, Object> values, String key) throws JSONException {
        return values.get(key) instanceof byte[] bytes ? new JSONArray(new String(bytes, StandardCharsets.UTF_8)) : new JSONArray();
    }
}
