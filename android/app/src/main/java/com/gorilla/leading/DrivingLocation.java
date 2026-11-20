package com.gorilla.leading;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Looper;
import android.os.SystemClock;

import java.util.function.Consumer;

final class DrivingLocation implements LocationListener {
    private final Context context;
    private final LocationManager manager;
    private final Consumer<Location> onFix;
    private Location latest;

    DrivingLocation(Context context, Consumer<Location> onFix) {
        this.context = context;
        this.onFix = onFix;
        manager = context.getSystemService(LocationManager.class);
    }

    static boolean allowed(Context context) {
        return precise(context)
            || context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    static boolean precise(Context context) {
        return context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    static boolean enabled(Context context) { return context.getSystemService(LocationManager.class).isLocationEnabled(); }

    static boolean fresh(Location location, long millis) {
        return location != null && location.getElapsedRealtimeNanos() > 0
            && SystemClock.elapsedRealtime() - location.getElapsedRealtimeMillis() <= millis;
    }

    void start(long interval) {
        stop();
        if (!allowed(context)) return;
        watch(LocationManager.NETWORK_PROVIDER, interval);
        if (precise(context)) watch(LocationManager.GPS_PROVIDER, interval);
    }

    private void watch(String provider, long interval) {
        if (!manager.hasProvider(provider)) return;
        try {
            manager.requestLocationUpdates(provider, interval, 0, this, Looper.getMainLooper());
            Location last = manager.getLastKnownLocation(provider);
            if (fresh(last, 30_000)) onLocationChanged(last);
        } catch (SecurityException | IllegalArgumentException ignored) {
            // Permissions and available providers can change while the screen is visible.
        }
    }

    @Override public void onLocationChanged(Location location) {
        if (latest != null && location.getElapsedRealtimeNanos() <= latest.getElapsedRealtimeNanos()) return;
        if (latest != null && fresh(latest, 10_000)
                && latest.hasAccuracy() && location.hasAccuracy()
                && location.getAccuracy() > Math.max(50, latest.getAccuracy() * 3)) return;
        latest = location;
        onFix.accept(location);
    }

    void stop() {
        manager.removeUpdates(this);
        latest = null;
    }
}
