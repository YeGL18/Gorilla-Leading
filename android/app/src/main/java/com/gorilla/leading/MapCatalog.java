package com.gorilla.leading;

import android.content.Context;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

final class MapCatalog {
    static final String AIRPORT = "https://www.hongkongairport.com/en/flights/airlines-information/airlines.page";
    static final String LPG = "https://www.emsd.gov.hk/tc/gas_safety/lpg_vehicle_scheme/publications/general/location_of_lpg_filling_station/index.html";
    static final String SEC = "https://data.gov.hk/en-data/dataset/hk-td-tis_26-locations-of-sec";
    static final String RLC = "https://data.gov.hk/en-data/dataset/hk-td-tis_25-junctions-with-rlc";

    record Site(ParkingMemory.Point point, String title, String detail, String glyph, int color, String source) {}

    record Airline(String code, String chinese, String english, String terminal,
                   List<String> aisles, List<Integer> zones) {
        String label(boolean englishLocale) { return code + " · " + (englishLocale ? english : chinese); }
        String searchable() { return (code + " " + chinese + " " + english).toLowerCase(Locale.ROOT); }
    }

    record Airport(List<Airline> airlines, List<Site> sites, String updatedAt) {}

    static Airport airport(Context context, boolean english) throws IOException, JSONException {
        JSONObject document = read(context, "airport_drop_off.json");
        JSONArray rows = document.getJSONArray("airlines");
        List<Airline> airlines = new ArrayList<>();
        for (int i = 0; i < rows.length(); i++) {
            JSONObject row = rows.getJSONObject(i);
            String terminal = row.getString("terminal");
            int first = terminal.equals("T1") ? 1 : 6;
            int last = terminal.equals("T1") ? 5 : 9;
            List<Integer> zones = new ArrayList<>();
            JSONArray zoneList = row.getJSONArray("dropOffZones");
            for (int j = 0; j < zoneList.length(); j++) {
                int zone = zoneList.getInt(j);
                if (zone >= first && zone <= last) zones.add(zone);
            }
            JSONArray aisleList = row.getJSONArray("checkInAisles");
            List<String> aisles = new ArrayList<>();
            for (int j = 0; j < aisleList.length(); j++) aisles.add(aisleList.getString(j));
            airlines.add(new Airline(row.getString("iata"), row.getString("nameChinese"),
                row.getString("nameEnglish"), terminal, List.copyOf(aisles), List.copyOf(zones)));
        }

        List<Site> sites = new ArrayList<>();
        JSONArray zones = document.getJSONArray("zones");
        for (int i = 0; i < zones.length(); i++) {
            JSONObject row = zones.getJSONObject(i);
            String number = row.getString("number");
            String title = row.getString("terminal") + " · " + (english ? "Drop-off zone " : "落客區 ") + number;
            String detail = row.optBoolean("approximate")
                ? (english ? "Approximate map position. Follow the signs at the airport." : "地圖位置屬估算，請跟從機場現場指示。")
                : (english ? "Passenger drop-off" : "旅客落客");
            sites.add(new Site(point(row), title, detail, number, 0xff246bfd, row.getString("sourceURL")));
        }
        return new Airport(List.copyOf(airlines), List.copyOf(sites), document.optString("updatedAt"));
    }

    static List<Site> lpg(Context context, boolean english) throws IOException, JSONException {
        JSONObject document = read(context, "lpg_stations.json");
        JSONArray rows = document.getJSONArray("stations");
        ArrayList<Site> result = new ArrayList<>();
        for (int i = 0; i < rows.length(); i++) {
            JSONObject row = rows.getJSONObject(i);
            ParkingMemory.Point point = point(row);
            if (!point.valid()) continue;
            String status = switch (row.optString("availability")) {
                case "open" -> english ? "Open in source catalog" : "資料列為開放";
                case "maintenance" -> english ? "Maintenance" : "維修中";
                case "construction" -> english ? "Under construction" : "興建中";
                case "revalidation" -> english ? "Revalidation" : "待重新核證";
                case "restricted" -> english ? "Restricted" : "有限制";
                default -> english ? "Status unavailable" : "狀態未有資料";
            };
            String dedicated = row.optBoolean("dedicated") ? (english ? "Dedicated LPG station" : "專用加氣站") : "";
            String detail = row.optString(english ? "addressEnglish" : "addressTraditionalChinese")
                + "\n" + status + (dedicated.isEmpty() ? "" : " · " + dedicated)
                + "\n" + (english ? "Source date " : "資料日期 ") + document.optString("retrievedOn");
            result.add(new Site(point, row.getString(english ? "nameEnglish" : "nameTraditionalChinese"),
                detail, "L", 0xff246bfd, LPG));
        }
        return List.copyOf(result);
    }

    static List<Site> cameras(Context context, boolean english) throws IOException, JSONException {
        JSONObject document = read(context, "traffic_cameras.json");
        JSONArray rows = document.getJSONArray("cameras");
        List<Site> result = new ArrayList<>();
        for (int i = 0; i < rows.length(); i++) {
            JSONObject row = rows.getJSONObject(i);
            ParkingMemory.Point point = point(row);
            if (!point.valid()) continue;
            String kind = row.getString("kind");
            if (!kind.equals("sec") && !kind.equals("rlc")) continue;
            boolean speed = kind.equals("sec");
            String title = speed ? (english ? "Speed camera" : "測速相機") : (english ? "Red-light camera" : "衝紅燈相機");
            int limit = row.optInt("roadSpeedLimitKmh");
            String site = row.getString(english ? "english" : "name");
            String detail = title + (limit > 0 ? " · " + limit + " km/h" : "")
                + "\n" + (english ? "Source date " : "資料日期 ") + document.optString("downloadedAt");
            result.add(new Site(point, site, detail, speed ? "S" : "R", 0xff246bfd, speed ? SEC : RLC));
        }
        return List.copyOf(result);
    }

    static List<Site> landmarks(Context context, boolean english) throws IOException, JSONException {
        List<Site> results = new ArrayList<>();
        try (var input = context.getAssets().open("hk_taxi_landmarks.json")) {
            JSONArray entries = new JSONArray(new String(ParkingMemory.readBounded(input, 1_000_000), StandardCharsets.UTF_8));
            for (int i = 0; i < entries.length(); i++) {
                JSONObject row = entries.getJSONObject(i);
                ParkingMemory.Point point = point(row);
                if (!point.valid()) continue;
                String kind = row.optString("category");
                String detail = english ? "Hong Kong taxi exam landmark" : "香港的士考試地點";
                results.add(new Site(point, row.getString("name"), detail + " · " + kind, "•", 0xff246bfd, ""));
            }
        }
        return List.copyOf(results);
    }

    private static ParkingMemory.Point point(JSONObject row) {
        return new ParkingMemory.Point(row.optDouble("latitude"), row.optDouble("longitude"));
    }

    private static JSONObject read(Context context, String file) throws IOException, JSONException {
        try (var stream = context.getAssets().open(file)) {
            return new JSONObject(new String(ParkingMemory.readBounded(stream, 1_000_000), StandardCharsets.UTF_8));
        }
    }
}
