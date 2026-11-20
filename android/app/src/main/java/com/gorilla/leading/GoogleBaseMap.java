package com.gorilla.leading;

import android.content.Context;
import android.view.View;
import android.widget.FrameLayout;

import com.google.android.gms.common.ConnectionResult;
import com.google.android.gms.common.GoogleApiAvailability;
import com.google.android.gms.maps.CameraUpdateFactory;
import com.google.android.gms.maps.GoogleMap;
import com.google.android.gms.maps.GoogleMapOptions;
import com.google.android.gms.maps.MapView;
import com.google.android.gms.maps.model.CameraPosition;
import com.google.android.gms.maps.model.LatLng;

/** The existing map view owns the gestures, overlays, and geographic camera. */
final class GoogleBaseMap implements AutoCloseable {
    private final FrameLayout frame;
    private final Runnable loaded;
    private MapView view;
    private GoogleMap google;
    private CameraPosition camera;
    private boolean active, satellite, closed, ready;
    private final Runnable timeout = () -> {
        if (!ready) close();
    };

    static GoogleBaseMap create(FrameLayout frame, Runnable loaded) {
        if (!BuildConfig.GOOGLE_MAPS_CONFIGURED) return null;
        Context context = frame.getContext();
        if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) != ConnectionResult.SUCCESS) return null;
        return new GoogleBaseMap(frame, loaded);
    }

    private GoogleBaseMap(FrameLayout frame, Runnable loaded) {
        this.frame = frame;
        this.loaded = loaded;
    }

    boolean ready() { return ready; }

    void camera(ParkingMemory.Point point, double zoom, double bearing, boolean satellite) {
        if (closed) return;
        this.satellite = satellite;
        CameraPosition next = new CameraPosition(new LatLng(point.latitude(), point.longitude()), (float) zoom, 0, (float) bearing);
        if (next.equals(camera) && (google == null || google.getMapType() == mapType())) return;
        camera = next;
        applyCamera();
    }

    void active(boolean value) {
        if (closed || active == value) return;
        active = value;
        if (value) {
            if (view == null) mount();
            if (view == null) return;
            view.onStart();
            view.onResume();
            applyCamera();
            if (!ready) frame.postDelayed(timeout, 15_000);
        } else if (view != null) {
            frame.removeCallbacks(timeout);
            view.onPause();
            view.onStop();
        }
    }

    private void mount() {
        GoogleMapOptions options = new GoogleMapOptions().mapType(mapType())
            .compassEnabled(false).mapToolbarEnabled(false).zoomControlsEnabled(false)
            .zoomGesturesEnabled(false).scrollGesturesEnabled(false).rotateGesturesEnabled(false).tiltGesturesEnabled(false);
        if (camera != null) options.camera(camera);
        view = new MapView(frame.getContext(), options);
        view.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        frame.addView(view, 0, new FrameLayout.LayoutParams(-1, -1));
        view.onCreate(null);
        view.getMapAsync(map -> {
            if (closed) return;
            google = map;
            applyCamera();
            map.setOnMapLoadedCallback(() -> {
                if (closed) return;
                ready = true;
                frame.removeCallbacks(timeout);
                loaded.run();
            });
        });
    }

    private int mapType() { return satellite ? GoogleMap.MAP_TYPE_HYBRID : GoogleMap.MAP_TYPE_NORMAL; }

    private void applyCamera() {
        if (google == null || !active) return;
        if (google.getMapType() != mapType()) google.setMapType(mapType());
        if (camera != null) google.moveCamera(CameraUpdateFactory.newCameraPosition(camera));
    }

    void lowMemory() { if (view != null) view.onLowMemory(); }

    @Override public void close() {
        if (closed) return;
        active(false);
        closed = true;
        ready = false;
        google = null;
        if (view != null) {
            view.onDestroy();
            frame.removeView(view);
            view = null;
        }
    }
}
