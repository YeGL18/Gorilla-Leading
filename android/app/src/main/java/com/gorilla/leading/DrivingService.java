package com.gorilla.leading;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.location.Location;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;

import java.util.Locale;

public final class DrivingService extends Service {
    static final String PARKING_CHANNEL = "parking_memory";
    static final String DRIVING_CHANNEL = "driving_status";
    static final int PARKING_ID = 41;
    static final int DRIVING_ID = 42;
    static final String OPEN_PARKING = "com.gorilla.leading.OPEN_PARKING";
    static final String STOP = "com.gorilla.leading.STOP_DRIVING";
    private static boolean running;
    private static String currentStatus = "";

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable stale = () -> publish(null);
    private DrivingLocation watch;
    private AutomaticParking automatic;
    private String lastText;
    private boolean english;

    static boolean running() { return running; }
    static String currentStatus() { return currentStatus; }

    static void channels(Context context) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        for (String id : new String[]{PARKING_CHANNEL, DRIVING_CHANNEL}) {
            NotificationChannel channel = new NotificationChannel(id,
                id.equals(PARKING_CHANNEL) ? "Parking memory / 泊車記憶" : "Driving status / 駕駛狀態",
                NotificationManager.IMPORTANCE_LOW);
            channel.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
            manager.createNotificationChannel(channel);
        }
    }

    static void showParking(Context context, ParkingMemory.Entry entry, boolean english) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        ParkingReminder.schedule(context, entry, english);
        ParkingWidget.refresh(context);
        if (entry == null) {
            manager.cancel(PARKING_ID);
            return;
        }
        channels(context);
        if (!manager.areNotificationsEnabled()) return;
        String title = english ? "Parked" : "已泊車";
        Notification publicView = notification(context, PARKING_CHANNEL)
            .setContentTitle(title).setWhen(entry.parkedAt()).setUsesChronometer(true).build();
        Notification note = notification(context, PARKING_CHANNEL)
            .setContentTitle(title)
            .setContentText(entry.floor().isEmpty() ? entry.address() : entry.floor() + " · " + entry.address())
            .setContentIntent(open(context, OPEN_PARKING, PARKING_ID))
            .setWhen(entry.parkedAt()).setUsesChronometer(true)
            .setPublicVersion(publicView).setOngoing(true).build();
        manager.notify(PARKING_ID, note);
    }

    private static PendingIntent open(Context context, String action, int id) {
        Intent intent = new Intent(context, MainActivity.class)
            .setAction(action).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        return PendingIntent.getActivity(context, id, intent, PendingIntent.FLAG_IMMUTABLE);
    }

    private static Notification.Builder notification(Context context, String channel) {
        return new Notification.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_STATUS);
    }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        if (intent == null || STOP.equals(intent.getAction()) || !DrivingLocation.allowed(this)) {
            stopSelf();
            return START_NOT_STICKY;
        }
        english = intent.getBooleanExtra("english", false);
        channels(this);
        lastText = english ? "Waiting for GPS" : "等候 GPS 定位";
        try {
            startForeground(DRIVING_ID, drivingNote(lastText), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
            running = true;
            currentStatus = lastText;
            ParkingWidget.refresh(this);
            if (watch == null) watch = new DrivingLocation(this, this::publish);
            if (automatic != null) automatic.close();
            automatic = new AutomaticParking(this, english);
            watch.start(3000);
        } catch (SecurityException e) {
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    private Notification drivingNote(String text) {
        Intent stop = new Intent(this, DrivingService.class).setAction(STOP);
        PendingIntent stopIntent = PendingIntent.getService(this, DRIVING_ID, stop, PendingIntent.FLAG_IMMUTABLE);
        return notification(this, DRIVING_CHANNEL)
            .setContentTitle(english ? "Driving status" : "駕駛狀態")
            .setContentText(text).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open(this, "com.gorilla.leading.OPEN_MAP", DRIVING_ID))
            .addAction(new Notification.Action.Builder(null, english ? "Stop" : "停止", stopIntent).build())
            .setOngoing(true).build();
    }

    private void publish(Location location) {
        if (location != null) {
            JourneyStore.get(this).capture(location, "");
            TrafficWarnings.get(this).fix(location);
            if (automatic != null) automatic.fix(location);
        }

        handler.removeCallbacks(stale);
        String text = english ? "Waiting for GPS" : "等候 GPS 定位";
        if (DrivingLocation.fresh(location, 12_000) && location.hasSpeed()) {
            int speed = Math.max(0, Math.round(location.getSpeed() * 3.6f));
            text = speed >= 6 ? String.format(Locale.ROOT, "%d km/h", speed) : (english ? "Stopped" : "已停定");
            handler.postDelayed(stale, 12_000);
        }
        if (!text.equals(lastText)) {
            lastText = text;
            currentStatus = text;
            ParkingWidget.refresh(this);
            getSystemService(NotificationManager.class).notify(DRIVING_ID, drivingNote(text));
        }
    }

    @Override public void onDestroy() {
        running = false;
        currentStatus = "";
        ParkingWidget.refresh(this);
        JourneyStore.get(this).finish();
        if (watch != null) watch.stop();
        if (automatic != null) automatic.close();
        handler.removeCallbacksAndMessages(null);
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}
