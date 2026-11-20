package com.gorilla.leading;

import java.io.IOException;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

final class MeterFeed {
    private static final String BASE = "https://resource.data.one.gov.hk/td/psiparkingspaces/";
    static final String SOURCE = "https://data.gov.hk/en-data/dataset/hk-td-msd_1-metered-parking-spaces-data";
    private static final long STATUS_MAX_AGE = 180_000;
    private static final long REFRESH_INTERVAL = 60_000;

    enum Vehicle {
        ALL("所有車型", "All vehicles", "AGC"),
        PRIVATE("私家車／的士", "Private car / taxi", "A"),
        LIGHT("輕型貨車", "Light goods vehicle", "AG"),
        HEAVY("中／重型貨車", "Medium / heavy goods vehicle", "G"),
        COACH("巴士／旅遊巴", "Bus / coach", "C");

        final String chinese, english, types;

        Vehicle(String chinese, String english, String types) {
            this.chinese = chinese;
            this.english = english;
            this.types = types;
        }

        String name(boolean en) { return en ? english : chinese; }
        boolean accepts(String type) { return this == ALL || (!type.isEmpty() && types.contains(type)); }
    }

    record Meter(String id, ParkingMemory.Point point, String chinese, String english,
                 String bayType, double fee, int minutes, int limit, String period) {}

    record Status(boolean operating, String occupancy) {}
    private record Nearby(Meter meter, double distance) {}

    private List<Meter> locations = List.of();
    private Map<String, Status> statuses = Map.of();
    private long locationsAt, checkedAt, statusesAt;

    List<MapCatalog.Site> nearby(ParkingMemory.Point center, Vehicle vehicle, boolean english) throws IOException {
        long now = System.currentTimeMillis();
        if (locations.isEmpty() || now - locationsAt > 86_400_000) {
            try {
                locations = locations(download("spaceinfo/parkingspaces.csv"));
                locationsAt = System.currentTimeMillis();
            } catch (IOException error) {
                if (locations.isEmpty()) throw error;
            }
        }
        if (checkedAt == 0 || now - checkedAt >= REFRESH_INTERVAL) {
            checkedAt = System.currentTimeMillis();
            try {
                statuses = statuses(download("occupancystatus/occupancystatus.csv"));
                statusesAt = System.currentTimeMillis();
            } catch (IOException ignored) {
                // A previously downloaded occupancy snapshot expires on its original deadline.
            }
        }
        now = System.currentTimeMillis();
        ArrayList<Nearby> candidates = new ArrayList<>();
        for (Meter meter : locations) {
            if (!vehicle.accepts(meter.bayType())) continue;
            double latitude = (meter.point().latitude() - center.latitude()) * 111_200;
            double longitude = (meter.point().longitude() - center.longitude()) * 103_000;
            double distance = latitude * latitude + longitude * longitude;
            if (distance <= 2_250_000) candidates.add(new Nearby(meter, distance));
        }
        candidates.sort(Comparator.comparingDouble(Nearby::distance));
        ArrayList<MapCatalog.Site> sites = new ArrayList<>();
        for (int i = 0; i < Math.min(100, candidates.size()); i++) {
            Meter meter = candidates.get(i).meter();
            Status status = now - statusesAt <= STATUS_MAX_AGE ? statuses.get(meter.id()) : null;
            sites.add(site(meter, status, english));
        }
        return List.copyOf(sites);
    }

    private static MapCatalog.Site site(Meter meter, Status status, boolean english) {
        String street = english ? meter.english() : meter.chinese();
        String title = meter.id() + " · " + street;
        String state = english ? "Occupancy unknown" : "佔用狀態未知";
        String glyph = "·";
        int color = 0xff526479;
        if (status != null) {
            if (!status.operating()) {
                state = english ? "Meter not in normal operation" : "咪錶未正常運作";
            } else if (status.occupancy().equals("V")) {
                state = english ? "Vacant at last update" : "更新時空置";
                glyph = "P";
                color = 0xff166657;
            } else if (status.occupancy().equals("O")) {
                state = english ? "Occupied at last update" : "更新時已佔用";
                glyph = "×";
                color = 0xff8c4954;
            }
        }
        String category = switch (meter.bayType()) {
            case "A" -> english ? "General vehicles" : "一般車輛";
            case "G" -> english ? "Goods vehicles" : "貨車";
            case "C" -> english ? "Buses / coaches" : "巴士／旅遊巴";
            default -> english ? "Vehicle type unknown" : "車型未有資料";
        };
        String fee = meter.minutes() > 0 && Double.isFinite(meter.fee()) && meter.fee() >= 0
            ? String.format(Locale.ROOT, english ? "%d min / HK$%.2f" : "%d 分鐘 / HK$%.2f", meter.minutes(), meter.fee())
            : (english ? "Fee unavailable" : "收費未有資料");
        String limit = meter.limit() > 0
            ? String.format(Locale.ROOT, english ? "Limit %d min per purchase" : "每次最長可購買 %d 分鐘", meter.limit())
            : (english ? "Time limit unavailable" : "泊車時限未有資料");
        String period = period(meter.period(), english);
        return new MapCatalog.Site(meter.point(), title, String.join("\n", state, category, fee, limit, period),
            glyph, color, SOURCE);
    }

    private static String period(String code, boolean en) {
        return switch (code.replaceAll("[0-9]", "")) {
            case "A" -> en ? "Mon–Sat 08:00–24:00, excluding public holidays" : "星期一至六 08:00–24:00（公眾假期除外）";
            case "B" -> en ? "Mon–Sat 08:00–20:00, excluding public holidays" : "星期一至六 08:00–20:00（公眾假期除外）";
            case "D" -> en ? "Mon–Sat 08:00–24:00; Sun and public holidays 10:00–22:00" : "星期一至六 08:00–24:00；星期日及公眾假期 10:00–22:00";
            case "E" -> en ? "Daily 07:00–20:00" : "每日 07:00–20:00";
            case "F" -> en ? "Daily 08:00–21:00" : "每日 08:00–21:00";
            case "G" -> en ? "Daily 07:00–19:00" : "每日 07:00–19:00";
            case "H" -> en ? "Daily 08:00–20:00" : "每日 08:00–20:00";
            case "J" -> en ? "Daily 08:00–24:00" : "每日 08:00–24:00";
            case "N" -> en ? "Daily 19:00–24:00" : "每日 19:00–24:00";
            case "P" -> en ? "Mon–Sat 08:00–20:00; no parking Sundays" : "星期一至六 08:00–20:00；星期日禁止泊車";
            case "Q" -> en ? "Mon–Sat 08:00–20:00; Sun and public holidays 10:00–22:00" : "星期一至六 08:00–20:00；星期日及公眾假期 10:00–22:00";
            case "S" -> en ? "Mon–Fri 17:00–24:00 (no parking 08:00–17:00); Sat 08:00–24:00; Sun and public holidays 10:00–22:00"
                : "星期一至五 17:00–24:00（08:00–17:00 禁止泊車）；星期六 08:00–24:00；星期日及公眾假期 10:00–22:00";
            case "T" -> en ? "Mon–Fri 17:30–24:00; Sat 08:00–24:00; Sun and public holidays 10:00–22:00"
                : "星期一至五 17:30–24:00；星期六 08:00–24:00；星期日及公眾假期 10:00–22:00";
            default -> (en ? "Hours unavailable" : "收費時段未有資料") + (code.isEmpty() ? "" : " (" + code + ")");
        };
    }

    static List<Meter> locations(String csv) throws IOException {
        HashMap<String, Meter> result = new HashMap<>();
        for (Map<String, String> row : records(csv, List.of("PoleId", "ParkingSpaceId", "Latitude", "Longitude", "VehicleType", "Street"))) {
            double latitude = decimal(row.get("Latitude")), longitude = decimal(row.get("Longitude"));
            if (!(latitude >= 22 && latitude <= 23 && longitude >= 113.5 && longitude <= 115)) continue;
            String id = row.get("ParkingSpaceId");
            if (id.isEmpty() || integer(row.get("PoleId")) > 90000) continue;
            String english = row.get("Street");
            String chinese = row.getOrDefault("Street_tc", "");
            if (chinese.isEmpty()) chinese = english;
            result.put(id, new Meter(id, new ParkingMemory.Point(latitude, longitude), chinese, english,
                row.get("VehicleType").toUpperCase(Locale.ROOT), decimal(row.getOrDefault("PaymentUnit", "")),
                integer(row.getOrDefault("TimeUnit", "")), integer(row.getOrDefault("LPP", "")),
                row.getOrDefault("OperatingPeriod", "")));
        }
        if (result.isEmpty()) throw new IOException("Meter dataset empty");
        return List.copyOf(result.values());
    }

    static Map<String, Status> statuses(String csv) throws IOException {
        HashMap<String, Status> result = new HashMap<>();
        for (Map<String, String> row : records(csv, List.of("ParkingSpaceId", "ParkingMeterStatus", "OccupancyStatus"))) {
            String id = row.get("ParkingSpaceId");
            if (!id.isEmpty()) result.put(id, new Status("N".equalsIgnoreCase(row.get("ParkingMeterStatus")),
                row.get("OccupancyStatus").toUpperCase(Locale.ROOT)));
        }
        if (result.isEmpty()) throw new IOException("Occupancy dataset empty");
        return result;
    }

    private static List<Map<String, String>> records(String text, List<String> required) throws IOException {
        ArrayList<Map<String, String>> result = new ArrayList<>();
        ArrayList<String> row = new ArrayList<>();
        List<String> header = null;
        StringBuilder value = new StringBuilder();
        boolean quoted = false;
        for (int i = 0; i <= text.length(); i++) {
            char c = i < text.length() ? text.charAt(i) : '\n';
            if (c == '\ufeff') continue;
            if (c == '"') {
                if (quoted && i + 1 < text.length() && text.charAt(i + 1) == '"') {
                    value.append('"');
                    i++;
                } else quoted = !quoted;
            } else if (!quoted && (c == ',' || c == '\r' || c == '\n')) {
                row.add(value.toString().trim());
                value.setLength(0);
                if (c == ',') continue;
                if (c == '\r' && i + 1 < text.length() && text.charAt(i + 1) == '\n') i++;
                if (header == null && row.containsAll(required)) header = List.copyOf(row);
                else if (header != null && row.size() == header.size()) {
                    HashMap<String, String> record = new HashMap<>();
                    for (int j = 0; j < header.size(); j++) record.put(header.get(j), row.get(j));
                    result.add(record);
                }
                row.clear();
            } else value.append(c);
        }
        if (quoted || header == null) throw new IOException("Invalid meter CSV");
        return result;
    }

    private static int integer(String number) {
        try { return Integer.parseInt(number); }
        catch (NumberFormatException ignored) { return 0; }
    }

    private static double decimal(String number) {
        try { return Double.parseDouble(number); }
        catch (NumberFormatException ignored) { return Double.NaN; }
    }

    private static String download(String path) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(BASE + path).openConnection();
        connection.setConnectTimeout(6500);
        connection.setReadTimeout(6500);
        connection.setRequestProperty("User-Agent", "GorillaLeadingAndroid/" + BuildConfig.VERSION_NAME);
        try (var stream = connection.getInputStream()) {
            return new String(ParkingMemory.readBounded(stream, 10_000_000), StandardCharsets.UTF_8);
        } finally {
            connection.disconnect();
        }
    }
}
