package com.gorilla.leading;

import android.Manifest;
import android.bluetooth.BluetoothDevice;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.Geocoder;
import android.location.Location;

import java.io.IOException;
import java.util.List;
import java.util.Locale;

final class AutomaticParking implements SensorEventListener, AutoCloseable {
    private final Context context;
    private final boolean english;
    private final ParkingMemory memory;
    private final SharedPreferences options;
    private final SensorManager sensors;
    private boolean receiverRegistered, pressureRegistered, closed;
    private Location last, stationary;
    private long drivingSince, lastDriving;
    private double pressureAltitude = Double.NaN, referenceAltitude = Double.NaN;
    private final BroadcastReceiver bluetooth = new BroadcastReceiver() {
        @Override public void onReceive(Context ignored, Intent intent) {
            if (!BluetoothDevice.ACTION_ACL_DISCONNECTED.equals(intent.getAction())
                    || !options.getBoolean("autoParking", false)
                    || context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) return;
            BluetoothDevice device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice.class);
            if (device == null || !device.getAddress().equals(options.getString("carBluetooth", ""))) return;
            if (DrivingLocation.fresh(last, 25_000) && lastDriving > 0 && last.getElapsedRealtimeMillis() - lastDriving < 240_000
                    && (!last.hasSpeed() || last.getSpeed() < 2.5f)) park(last);
        }
    };

    AutomaticParking(Context context, boolean english) {
        this.context = context;
        this.english = english;
        memory = ParkingMemory.shared(context);
        options = JourneyStore.get(context).options();
        sensors = context.getSystemService(SensorManager.class);
        refresh();
    }

    void fix(Location location) {
        if (closed) return;
        refresh();
        if (!options.getBoolean("autoParking", false) || !DrivingLocation.fresh(location, 10_000)
                || !location.hasAccuracy() || location.getAccuracy() > 50 || !location.hasSpeed()) return;
        last = location;
        long time = location.getElapsedRealtimeMillis();
        float speed = location.getSpeed();
        if (speed >= 3.5) {
            if (lastDriving == 0 || time - lastDriving > 15_000) drivingSince = time;
            if (speed >= 6.0f && Double.isFinite(pressureAltitude)) referenceAltitude = pressureAltitude;
            lastDriving = time;
            stationary = null;
            ParkingMemory.Entry parked = memory.active();
            if (parked != null && time - drivingSince >= 15_000 && JourneyStore.meters(point(location), parked.point()) >= 180) {
                try {
                    memory.update(parked.leave(System.currentTimeMillis()));
                    DrivingService.showParking(context, null, english);
                } catch (IOException ignored) {}
            }
            return;
        }
        if (speed >= 1.4 || lastDriving == 0 || time - lastDriving >= 260_000 || time - drivingSince < 12_000) {
            stationary = null;
            return;
        }
        if (stationary == null || JourneyStore.meters(point(stationary), point(location)) > 55) stationary = location;
        else if (time - stationary.getElapsedRealtimeMillis() >= 80_000) park(stationary);
    }

    private void park(Location location) {
        if (memory.active() != null) return;
        ParkingMemory.Point point = point(location);
        String coordinates = String.format(Locale.ROOT, "%.5f, %.5f", point.latitude(), point.longitude());
        ParkingFloorLearning.Sample pressure = floorSample();
        String floor = floor(point, pressure);
        try {
            ParkingMemory.Entry saved = memory.park(point, coordinates, floor, "", pressure);
            DrivingService.showParking(context, saved, english);
            if (Geocoder.isPresent()) new Geocoder(context, english ? Locale.ENGLISH : Locale.forLanguageTag("zh-HK"))
                .getFromLocation(point.latitude(), point.longitude(), 1, new Geocoder.GeocodeListener() {
                    @Override public void onGeocode(List<android.location.Address> results) {
                        if (results.isEmpty() || results.get(0).getAddressLine(0) == null) return;
                        new android.os.Handler(context.getMainLooper()).post(() -> updateAddress(saved, coordinates, results.get(0).getAddressLine(0)));
                    }
                });
        } catch (IOException | RuntimeException ignored) {}
        lastDriving = 0;
        stationary = null;
    }

    private void updateAddress(ParkingMemory.Entry saved, String coordinates, String label) {
        if (closed) return;
        ParkingMemory.Entry current = memory.find(saved.id());
        if (current == null || !current.active() || !current.address().equals(coordinates)) return;
        try {
            ParkingMemory.Entry updated = current.details(label.substring(0, Math.min(240, label.length())), current.floor(), current.bay());
            memory.update(updated);
            DrivingService.showParking(context, updated, english);
        } catch (IOException ignored) {}
    }

    private ParkingFloorLearning.Sample floorSample() {
        String reference = options.getString("floorReference", "");
        if (reference.isEmpty() || !Double.isFinite(referenceAltitude) || !Double.isFinite(pressureAltitude)) return null;
        try {
            var sample = new ParkingFloorLearning.Sample(Integer.parseInt(reference), pressureAltitude - referenceAltitude, null);
            return sample.valid() ? sample : null;
        } catch (NumberFormatException error) { return null; }
    }

    private String floor(ParkingMemory.Point point, ParkingFloorLearning.Sample sample) {
        if (sample == null) return "";
        ParkingMemory.Snapshot data = memory.snapshot();
        ParkingArea best = data.areas().stream().filter(area -> area.covers(point)).min(java.util.Comparator
            .comparingDouble((ParkingArea area) -> area.boundary().isEmpty() ? 1 : 0)
            .thenComparingDouble(area -> JourneyStore.meters(area.center(), point))).orElse(null);
        List<ParkingMemory.Entry> history = best == null ? List.of() : data.entries().stream()
            .filter(entry -> best.members().contains(entry.id())).toList();
        return ParkingFloorLearning.label(ParkingFloorLearning.estimate(sample, history));
    }

    private void refresh() {
        boolean enabled = options.getBoolean("autoParking", false);
        boolean wantsPressure = enabled && !options.getString("floorReference", "").isBlank();
        if (wantsPressure && !pressureRegistered && sensors != null) {
            Sensor sensor = sensors.getDefaultSensor(Sensor.TYPE_PRESSURE);
            if (sensor != null) pressureRegistered = sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL);
        } else if (!wantsPressure && pressureRegistered) {
            sensors.unregisterListener(this);
            pressureRegistered = false;
        }
        boolean wantsBluetooth = enabled && !options.getString("carBluetooth", "").isBlank()
            && context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED;
        if (wantsBluetooth && !receiverRegistered) {
            context.registerReceiver(bluetooth, new IntentFilter(BluetoothDevice.ACTION_ACL_DISCONNECTED), Context.RECEIVER_EXPORTED);
            receiverRegistered = true;
        } else if (!wantsBluetooth && receiverRegistered) {
            context.unregisterReceiver(bluetooth);
            receiverRegistered = false;
        }
    }

    @Override public void onSensorChanged(SensorEvent event) {
        double altitude = SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE, event.values[0]);
        if (Double.isFinite(altitude)) pressureAltitude = Double.isFinite(pressureAltitude)
            ? pressureAltitude * .8 + altitude * .2 : altitude;
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}

    private static ParkingMemory.Point point(Location location) {
        return new ParkingMemory.Point(location.getLatitude(), location.getLongitude());
    }

    @Override public void close() {
        closed = true;
        if (receiverRegistered) context.unregisterReceiver(bluetooth);
        if (pressureRegistered) sensors.unregisterListener(this);
    }
}
