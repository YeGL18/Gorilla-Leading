package com.gorilla.leading;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.location.Location;
import android.media.AudioAttributes;
import android.media.SoundPool;
import android.os.SystemClock;
import android.speech.tts.TextToSpeech;

import org.json.JSONArray;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;

final class TrafficWarnings {
    record Camera(String id, ParkingMemory.Point point, String zh, String en, String kind, int limit, int direction) {}
    record Warning(Camera camera, int meters, long shownUntil) {}
    private record Approach(double distance, long timestamp) {}

    private static TrafficWarnings singleton;
    private final Context context;
    private final SharedPreferences options;
    private final HashMap<String, Approach> previous = new HashMap<>();
    private final HashSet<String> alerted = new HashSet<>();
    private volatile List<Camera> cameras;
    private boolean loading;
    private long lastAlert, lastFix;
    private Warning current;
    private SoundPool sounds;
    private int beep;
    private boolean soundReady;
    private TextToSpeech speech;
    private boolean speechReady;
    private String pendingSpeech;

    static TrafficWarnings get(Context context) {
        if (singleton == null) singleton = new TrafficWarnings(context.getApplicationContext());
        return singleton;
    }

    private TrafficWarnings(Context context) {
        this.context = context;
        options = JourneyStore.get(context).options();
    }

    Warning visible() {
        return options.getBoolean("cameraAlerts", false) && current != null
            && current.shownUntil > SystemClock.elapsedRealtime() ? current : null;
    }

    void fix(Location location) {
        if (!options.getBoolean("cameraAlerts", false)) {
            previous.clear();
            current = null;
            return;
        }
        if (!DrivingLocation.fresh(location, 5000) || !location.hasSpeed() || location.getSpeed() < 3
                || !location.hasAccuracy() || location.getAccuracy() > 35 || !location.hasBearing()
                || (location.hasBearingAccuracy() && location.getBearingAccuracyDegrees() > 30)) {
            previous.clear();
            return;
        }
        long timestamp = location.getElapsedRealtimeMillis();
        if (timestamp <= lastFix) return;
        lastFix = timestamp;
        if (cameras == null) {
            load();
            return;
        }
        ParkingMemory.Point point = new ParkingMemory.Point(location.getLatitude(), location.getLongitude());
        double radius = Math.min(300, Math.max(30, location.getSpeed() * 8));
        Camera nearest = null;
        double best = radius;
        for (Camera camera : cameras) {
            double distance = JourneyStore.meters(point, camera.point);
            if (distance > 800) {
                previous.remove(camera.id);
                alerted.remove(camera.id);
                continue;
            }
            Approach old = previous.put(camera.id, new Approach(distance, timestamp));
            if (old == null || timestamp - old.timestamp > 5000 || old.distance - distance < 2 || distance <= 25 || distance > best) continue;
            double bearing = bearing(point, camera.point);
            double angle = difference(location.getBearing(), bearing);
            if (angle > 35 || distance * Math.sin(Math.toRadians(angle)) > Math.max(25, location.getAccuracy() + 10)) continue;
            if (camera.direction >= 0 && difference(location.getBearing(), camera.direction) > 65) continue;
            nearest = camera;
            best = distance;
        }
        if (nearest == null) return;
        long now = SystemClock.elapsedRealtime();
        current = new Warning(nearest, (int) Math.round(best), now + 4500);
        if (!alerted.contains(nearest.id) && (lastAlert == 0 || now - lastAlert >= 12_000)) {
            alerted.add(nearest.id);
            lastAlert = now;
            warn(nearest);
        }
    }

    private void load() {
        if (loading) return;
        loading = true;
        JourneyStore.get(context).async(() -> {
            try (var stream = context.getAssets().open("traffic_cameras.json")) {
                JSONArray rows = new JSONObject(new String(ParkingMemory.readBounded(stream, 1_000_000),
                    StandardCharsets.UTF_8)).getJSONArray("cameras");
                List<Camera> results = new ArrayList<>();
                for (int i = 0; i < rows.length(); i++) {
                    JSONObject row = rows.getJSONObject(i);
                    ParkingMemory.Point point = new ParkingMemory.Point(row.getDouble("latitude"), row.getDouble("longitude"));
                    if (!point.valid()) continue;
                    String en = row.getString("english");
                    results.add(new Camera(row.getString("id"), point, row.getString("name"), en, row.getString("kind"),
                        row.optInt("roadSpeedLimitKmh", 0), direction(en)));
                }
                return List.copyOf(results);
            }
        }, value -> { cameras = value; prepareSound(); }, () -> loading = false);
    }

    private static int direction(String name) {
        String condensed = name.replace("-", "").replace(" ", "").toUpperCase(Locale.ROOT);
        String[] labels = {"NORTH", "NORTHEAST", "EAST", "SOUTHEAST", "SOUTH", "SOUTHWEST", "WEST", "NORTHWEST"};
        for (int i = 0; i < labels.length; i++) if (condensed.contains("(" + labels[i] + "BOUND)")) return i * 45;
        return -1;
    }

    private static double difference(double a, double b) { return Math.abs((a - b + 540) % 360 - 180); }

    private static double bearing(ParkingMemory.Point a, ParkingMemory.Point b) {
        double lat1 = Math.toRadians(a.latitude()), lat2 = Math.toRadians(b.latitude());
        double delta = Math.toRadians(b.longitude() - a.longitude());
        return (Math.toDegrees(Math.atan2(Math.sin(delta) * Math.cos(lat2),
            Math.cos(lat1) * Math.sin(lat2) - Math.sin(lat1) * Math.cos(lat2) * Math.cos(delta))) + 360) % 360;
    }

    static String label(Camera camera, boolean english) {
        if (!camera.kind.equals("sec")) return english ? "Red-light camera" : "衝紅燈相機";
        return (english ? "Speed camera" : "測速相機") + (camera.limit > 0 ? " · " + camera.limit + " km/h" : "");
    }

    private void prepareSound() {
        if (sounds != null) return;
        sounds = new SoundPool.Builder().setMaxStreams(1)
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build();
        sounds.setOnLoadCompleteListener((pool, sample, status) -> { if (status == 0) soundReady = true; });
        try (var file = context.getAssets().openFd("camera_alert.wav")) { beep = sounds.load(file, 1); }
        catch (java.io.IOException ignored) {}
    }

    private void warn(Camera camera) {
        String language = options.getString("cameraLanguage", "system");
        SwiftStrings localization = new SwiftStrings(context, language);
        boolean english = !localization.chinese();
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        NotificationChannel channel = new NotificationChannel("camera_approach", "Traffic cameras / 交通相機", NotificationManager.IMPORTANCE_LOW);
        manager.createNotificationChannel(channel);
        if (manager.areNotificationsEnabled()) {
            Notification note = new Notification.Builder(context, channel.getId()).setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(label(camera, english)).setContentText(english ? camera.en : camera.zh)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setTimeoutAfter(5500).setOnlyAlertOnce(true).build();
            manager.notify(46, note);
        }
        if (!options.getBoolean("cameraSound", true)) return;
        if (soundReady) sounds.play(beep, 1, 1, 0, 0, 1);
        if (!options.getBoolean("cameraSpeech", true)) return;
        String text = camera.kind.equals("sec") && camera.limit > 0
            ? localization.translate("限速", "Speed limit") + " " + camera.limit
            : localization.translate(label(camera, false), label(camera, true));
        if (speechReady) speak(localization.locale(), text);
        else {
            pendingSpeech = text;
            if (speech == null) speech = new TextToSpeech(context, status -> {
                speechReady = status == TextToSpeech.SUCCESS;
                if (speechReady && pendingSpeech != null) speak(localization.locale(), pendingSpeech);
                pendingSpeech = null;
            });
        }
    }

    private void speak(Locale locale, String text) {
        if (speech == null || speech.setLanguage(locale) < TextToSpeech.LANG_AVAILABLE) return;
        speech.speak(text, TextToSpeech.QUEUE_FLUSH, null, "gorilla-traffic-camera");
    }
}
