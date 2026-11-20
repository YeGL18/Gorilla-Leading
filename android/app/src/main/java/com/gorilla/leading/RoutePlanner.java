package com.gorilla.leading;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

final class RoutePlanner {
    static final String ATTRIBUTION = "https://routing.openstreetmap.de/about.html";
    private static final String BASE = "https://routing.openstreetmap.de/routed-car/route/v1/driving/";
    private static long lastRequest;

    record Step(String type, String modifier, String street, double distance, ParkingMemory.Point point) {}
    record Route(List<ParkingMemory.Point> points, List<Step> steps, double meters, double seconds) {}

    static List<Route> calculate(ParkingMemory.Point from, List<ParkingMemory.Point> stops) throws IOException, JSONException {
        if (stops.isEmpty() || stops.size() > 2) throw new IOException("Invalid route destinations");
        synchronized (RoutePlanner.class) {
            long now = android.os.SystemClock.elapsedRealtime();
            if (now - lastRequest < 1000 && lastRequest != 0) throw new IOException("Route request is busy");
            lastRequest = now;
        }
        List<ParkingMemory.Point> points = new ArrayList<>();
        points.add(from);
        points.addAll(stops);
        String coordinates = points.stream().map(point -> String.format(Locale.ROOT, "%.6f,%.6f",
            point.longitude(), point.latitude())).collect(java.util.stream.Collectors.joining(";"));
        HttpURLConnection connection = (HttpURLConnection) new URL(BASE + coordinates
            + "?alternatives=" + (stops.size() == 1) + "&overview=simplified&geometries=geojson&steps=true&generate_hints=false").openConnection();
        connection.setConnectTimeout(7000);
        connection.setReadTimeout(9000);
        connection.setRequestProperty("User-Agent", "GorillaLeadingAndroid/" + BuildConfig.VERSION_NAME + " (com.gorilla.leading)");
        try (var stream = connection.getInputStream()) {
            JSONObject response = new JSONObject(new String(ParkingMemory.readBounded(stream, 2_000_000), StandardCharsets.UTF_8));
            if (!response.optString("code").equals("Ok")) throw new IOException("No driving route");
            JSONArray entries = response.getJSONArray("routes");
            List<Route> routes = new ArrayList<>();
            for (int i = 0; i < Math.min(entries.length(), 3); i++) routes.add(route(entries.getJSONObject(i)));
            if (routes.isEmpty()) throw new IOException("No driving route");
            return List.copyOf(routes);
        } finally {
            connection.disconnect();
        }
    }

    private static Route route(JSONObject entry) throws JSONException {
        JSONArray points = entry.getJSONObject("geometry").getJSONArray("coordinates");
        if (points.length() < 2 || points.length() > 18_000) throw new JSONException("Unexpected route length");
        ArrayList<ParkingMemory.Point> line = new ArrayList<>();
        for (int i = 0; i < points.length(); i++) line.add(point(points.getJSONArray(i)));
        ArrayList<Step> steps = new ArrayList<>();
        JSONArray legs = entry.getJSONArray("legs");
        for (int i = 0; i < legs.length(); i++) {
            JSONArray rows = legs.getJSONObject(i).getJSONArray("steps");
            for (int j = 0; j < rows.length(); j++) {
                JSONObject step = rows.getJSONObject(j), maneuver = step.getJSONObject("maneuver");
                steps.add(new Step(maneuver.getString("type"), maneuver.optString("modifier"), step.optString("name"),
                    step.getDouble("distance"), point(maneuver.getJSONArray("location"))));
            }
        }
        double meters = entry.getDouble("distance"), seconds = entry.getDouble("duration");
        if (!Double.isFinite(meters) || !Double.isFinite(seconds) || meters < 0 || seconds < 0) {
            throw new JSONException("Invalid route estimate");
        }
        return new Route(List.copyOf(line), List.copyOf(steps), meters, seconds);
    }

    private static ParkingMemory.Point point(JSONArray lonLat) throws JSONException {
        ParkingMemory.Point point = new ParkingMemory.Point(lonLat.getDouble(1), lonLat.getDouble(0));
        if (!point.valid()) throw new JSONException("Invalid route coordinate");
        return point;
    }
}
