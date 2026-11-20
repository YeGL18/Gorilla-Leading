package com.gorilla.leading;

import android.app.Activity;
import android.hardware.GeomagneticField;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.Location;
import android.view.Surface;

import java.util.function.DoubleConsumer;

final class PhoneHeading implements SensorEventListener {
    private final Activity activity;
    private final SensorManager sensors;
    private final DoubleConsumer onChange;
    private final float[] base = new float[9], rotation = new float[9], orientation = new float[3];
    private float declination;
    private boolean running;

    PhoneHeading(Activity activity, DoubleConsumer onChange) {
        this.activity = activity;
        this.onChange = onChange;
        sensors = activity.getSystemService(SensorManager.class);
    }

    void active(boolean wanted) {
        if (sensors == null || wanted == running) return;
        if (!wanted) {
            sensors.unregisterListener(this);
            running = false;
            return;
        }
        Sensor sensor = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
        if (sensor != null) running = sensors.registerListener(this, sensor, 100_000);
    }

    void reference(Location location) {
        if (location == null) return;
        declination = new GeomagneticField((float) location.getLatitude(), (float) location.getLongitude(),
            (float) location.getAltitude(), location.getTime()).getDeclination();
    }

    @Override public void onSensorChanged(SensorEvent event) {
        SensorManager.getRotationMatrixFromVector(base, event.values);
        int displayRotation = activity.getDisplay() == null ? Surface.ROTATION_0 : activity.getDisplay().getRotation();
        int x = SensorManager.AXIS_X, y = SensorManager.AXIS_Y;
        if (displayRotation == Surface.ROTATION_90) { x = SensorManager.AXIS_Y; y = SensorManager.AXIS_MINUS_X; }
        if (displayRotation == Surface.ROTATION_180) { x = SensorManager.AXIS_MINUS_X; y = SensorManager.AXIS_MINUS_Y; }
        if (displayRotation == Surface.ROTATION_270) { x = SensorManager.AXIS_MINUS_Y; y = SensorManager.AXIS_X; }
        if (!SensorManager.remapCoordinateSystem(base, x, y, rotation)) return;
        SensorManager.getOrientation(rotation, orientation);
        onChange.accept((Math.toDegrees(orientation[0]) + declination + 360) % 360);
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}
}
