package com.gorilla.leading;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

record ParkingArea(String id, String name, ParkingMemory.Point center, double radius, long createdAt,
                   boolean named, List<ParkingMemory.Point> boundary, List<String> members) {
    static final int MAX_VERTICES = 24;
    private static final double DEFAULT_RADIUS = 180;

    ParkingArea {
        boundary = List.copyOf(boundary);
        members = List.copyOf(members);
    }

    String displayName() { return name.isBlank() ? String.format(java.util.Locale.ROOT, "%.5f, %.5f", center.latitude(), center.longitude()) : name; }

    boolean covers(ParkingMemory.Point point) {
        return boundary.isEmpty() ? JourneyStore.meters(center, point) <= radius : contains(boundary, point);
    }

    ParkingArea edit(String name, List<ParkingMemory.Point> vertices) {
        return new ParkingArea(id, name, center, radius, createdAt, named || !this.name.equals(name), vertices, members);
    }

    private ParkingArea learn(List<ParkingMemory.Entry> records) {
        List<ParkingMemory.Point> points = boundary.isEmpty() ? records.stream().map(ParkingMemory.Entry::point).toList() : boundary;
        if (points.isEmpty()) return this;
        ParkingMemory.Point middle = midpoint(points);
        double farthest = points.stream().mapToDouble(point -> JourneyStore.meters(middle, point)).max().orElse(0);
        double extent = boundary.isEmpty() ? Math.min(DEFAULT_RADIUS, Math.max(25, farthest + 25)) : Math.max(25, farthest);
        String learnedName = !named && (name.isBlank() || name.matches("[-0-9., ]+"))
            ? records.stream().map(ParkingMemory.Entry::address).filter(address -> !address.isBlank() && !address.matches("[-0-9., ]+"))
                .findFirst().orElse(name)
            : name;
        return new ParkingArea(id, learnedName, middle, extent, createdAt, named, boundary, records.stream().map(ParkingMemory.Entry::id).toList());
    }

    static List<ParkingArea> reconcile(List<ParkingArea> existing, List<ParkingMemory.Entry> records) {
        Map<String, ParkingArea> areas = new LinkedHashMap<>();
        Map<String, String> assigned = new LinkedHashMap<>();
        Map<String, List<ParkingMemory.Entry>> grouped = new LinkedHashMap<>();
        for (ParkingArea area : existing) {
            areas.put(area.id, area);
            grouped.put(area.id, new ArrayList<>());
            for (String member : area.members) assigned.put(member, area.id);
        }
        for (int i = records.size() - 1; i >= 0; i--) {
            ParkingMemory.Entry entry = records.get(i);
            String id = assigned.get(entry.id());
            if (id == null) continue;
            grouped.get(id).add(entry);
        }
        for (int i = records.size() - 1; i >= 0; i--) {
            ParkingMemory.Entry entry = records.get(i);
            if (assigned.containsKey(entry.id())) continue;
            ParkingArea area = match(areas.values(), entry);
            if (area == null) {
                String id = UUID.nameUUIDFromBytes(("lot:" + entry.id()).getBytes(StandardCharsets.UTF_8)).toString();
                area = new ParkingArea(id, entry.address(), entry.point(), 25, entry.parkedAt(), false, List.of(), List.of());
                grouped.put(id, new ArrayList<>());
            }
            List<ParkingMemory.Entry> members = grouped.get(area.id);
            members.add(entry);
            areas.put(area.id, area.learn(members));
        }
        List<ParkingArea> result = new ArrayList<>();
        for (ParkingArea area : areas.values()) {
            List<ParkingMemory.Entry> members = grouped.get(area.id);
            if (!members.isEmpty() || area.named || !area.boundary.isEmpty()) {
                ParkingArea cleaned = new ParkingArea(area.id, area.name, area.center, area.radius, area.createdAt,
                    area.named, area.boundary, List.of());
                result.add(cleaned.learn(members));
            }
        }
        return List.copyOf(result);
    }

    private static ParkingArea match(Iterable<ParkingArea> areas, ParkingMemory.Entry entry) {
        ParkingArea best = null;
        double bestScore = Double.POSITIVE_INFINITY;
        for (ParkingArea area : areas) {
            double distance = JourneyStore.meters(area.center, entry.point());
            double score;
            if (!area.boundary.isEmpty()) {
                if (!area.covers(entry.point())) continue;
                score = distance / (1 + distance) - 2;
            } else {
                boolean sameName = !area.name.isBlank() && !area.name.matches("[-0-9., ]+")
                    && area.name.equalsIgnoreCase(entry.address());
                double limit = sameName ? DEFAULT_RADIUS : Math.min(60, area.radius + 20);
                if (distance > limit) continue;
                score = distance / limit - (sameName ? 1 : 0);
            }
            if (score < bestScore) {
                best = area;
                bestScore = score;
            }
        }
        return best;
    }

    JSONObject json() throws JSONException {
        JSONArray vertices = new JSONArray();
        for (var point : boundary) vertices.put(new JSONObject().put("latitude", point.latitude()).put("longitude", point.longitude()));
        return new JSONObject().put("id", id).put("name", name).put("latitude", center.latitude())
            .put("longitude", center.longitude()).put("radius", radius).put("createdAt", createdAt)
            .put("named", named).put("boundary", vertices).put("members", new JSONArray(members));
    }

    static ParkingArea parse(JSONObject json) throws JSONException {
        String id = UUID.fromString(json.getString("id")).toString();
        String name = json.getString("name");
        double radius = json.getDouble("radius");
        long createdAt = json.getLong("createdAt");
        var center = new ParkingMemory.Point(json.getDouble("latitude"), json.getDouble("longitude"));
        List<ParkingMemory.Point> vertices = vertices(json.getJSONArray("boundary"));
        JSONArray items = json.getJSONArray("members");
        ArrayList<String> members = new ArrayList<>();
        for (int i = 0; i < items.length(); i++) members.add(UUID.fromString(items.getString(i)).toString());
        if (!center.valid() || name.length() > 240 || !Double.isFinite(radius) || radius < 1 || radius > 100_000
                || createdAt <= 0 || members.size() != new HashSet<>(members).size()) throw new JSONException("Invalid parking area");
        return new ParkingArea(id, name, center, radius, createdAt, json.optBoolean("named"), vertices, members);
    }

    static List<ParkingMemory.Point> vertices(JSONArray items) throws JSONException {
        if (items == null || items.length() == 0) return List.of();
        if (items.length() > MAX_VERTICES) throw new JSONException("Too many parking boundary vertices");
        ArrayList<ParkingMemory.Point> vertices = new ArrayList<>();
        for (int i = 0; i < items.length(); i++) {
            JSONObject vertex = items.getJSONObject(i);
            vertices.add(new ParkingMemory.Point(vertex.getDouble("latitude"), vertex.getDouble("longitude")));
        }
        if (!valid(vertices)) throw new JSONException("Invalid parking boundary");
        return List.copyOf(vertices);
    }

    private record XY(double x, double y) {
        double cross(XY b, XY c) { return (b.x - x) * (c.y - y) - (b.y - y) * (c.x - x); }
        boolean within(XY a, XY b) {
            return x >= Math.min(a.x, b.x) && x <= Math.max(a.x, b.x)
                && y >= Math.min(a.y, b.y) && y <= Math.max(a.y, b.y);
        }
    }

    static boolean valid(List<ParkingMemory.Point> vertices) {
        if (vertices.size() < 3 || vertices.size() > MAX_VERTICES || vertices.stream().anyMatch(point -> !point.valid())) return false;
        List<XY> points = projected(vertices, vertices.get(0));
        double area = 0;
        for (int i = 0; i < points.size(); i++) {
            XY a = points.get(i), b = points.get((i + 1) % points.size());
            if (Math.hypot(a.x - b.x, a.y - b.y) < 1 || Math.hypot(a.x, a.y) > 30_000) return false;
            area += a.x * b.y - b.x * a.y;
            for (int j = i + 2; j < points.size(); j++) {
                if (i == 0 && j == points.size() - 1) continue;
                if (intersects(a, b, points.get(j), points.get((j + 1) % points.size()))) return false;
            }
        }
        return Math.abs(area) >= 50;
    }

    static boolean contains(List<ParkingMemory.Point> vertices, ParkingMemory.Point coordinate) {
        if (vertices.size() < 3) return false;
        ParkingMemory.Point anchor = vertices.get(0);
        List<XY> points = projected(vertices, anchor);
        XY target = projected(List.of(coordinate), anchor).get(0);
        boolean inside = false;
        for (int i = 0; i < points.size(); i++) {
            XY a = points.get(i), b = points.get((i + 1) % points.size());
            if (Math.abs(a.cross(b, target)) < .001 && target.within(a, b)) return true;
            if ((a.y > target.y) != (b.y > target.y)
                    && a.x + (b.x - a.x) * (target.y - a.y) / (b.y - a.y) > target.x) inside = !inside;
        }
        return inside;
    }

    private static boolean intersects(XY a, XY b, XY c, XY d) {
        double abC = a.cross(b, c), abD = a.cross(b, d), cdA = c.cross(d, a), cdB = c.cross(d, b);
        return (abC * abD < 0 && cdA * cdB < 0)
            || (Math.abs(abC) < .001 && c.within(a, b)) || (Math.abs(abD) < .001 && d.within(a, b))
            || (Math.abs(cdA) < .001 && a.within(c, d)) || (Math.abs(cdB) < .001 && b.within(c, d));
    }

    private static List<XY> projected(List<ParkingMemory.Point> vertices, ParkingMemory.Point center) {
        double xScale = 111_000 * Math.max(.2, Math.cos(Math.toRadians(center.latitude())));
        return vertices.stream().map(point -> new XY(Math.IEEEremainder(point.longitude() - center.longitude(), 360) * xScale,
            (point.latitude() - center.latitude()) * 111_000)).toList();
    }

    private static ParkingMemory.Point midpoint(List<ParkingMemory.Point> points) {
        double latitude = 0, longitude = 0;
        double first = points.get(0).longitude();
        for (var point : points) {
            latitude += point.latitude();
            longitude += Math.IEEEremainder(point.longitude() - first, 360);
        }
        return new ParkingMemory.Point(latitude / points.size(), Math.IEEEremainder(first + longitude / points.size(), 360));
    }
}
