package com.gorilla.leading;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Pattern;

final class ParkingFloorLearning {
    private static final Pattern BASEMENT = Pattern.compile("B([0-9]{1,2})F?");
    private static final Pattern ABOVE = Pattern.compile("([0-9]{1,2})F?");
    record Sample(int reference, double height, Integer confirmed) {
        boolean valid() {
            return reference >= -10 && reference <= 30 && Double.isFinite(height) && Math.abs(height) <= 120
                && (confirmed == null || (confirmed >= -10 && confirmed <= 30));
        }
    }

    private record Profile(int floor, double height, double spread) {}

    static int estimate(Sample sample, List<ParkingMemory.Entry> history) {
        Map<Integer, List<Double>> groups = new LinkedHashMap<>();
        for (ParkingMemory.Entry entry : history) {
            Sample previous = entry.pressure();
            if (previous == null || previous.confirmed == null || previous.reference != sample.reference) continue;
            int levels = previous.confirmed - previous.reference;
            double height = previous.height;
            double ratio = levels == 0 ? 0 : height / levels;
            if (levels == 0 ? Math.abs(height) > 1.5 : ratio < 1.5 || ratio > 10) continue;
            groups.computeIfAbsent(previous.confirmed, ignored -> new ArrayList<>()).add(height);
        }
        List<Profile> profiles = new ArrayList<>();
        for (var group : groups.entrySet()) {
            if (group.getValue().size() < 2) continue;
            double center = median(group.getValue());
            double spread = median(group.getValue().stream().map(height -> Math.abs(height - center)).toList());
            if (spread <= 1.5) profiles.add(new Profile(group.getKey(), center, spread));
        }
        profiles.sort(Comparator.comparingDouble(profile -> Math.abs(profile.height - sample.height)));
        if (!profiles.isEmpty()) {
            Profile best = profiles.get(0);
            double error = Math.abs(best.height - sample.height);
            double margin = profiles.size() > 1 ? Math.abs(profiles.get(1).height - sample.height) - error : Double.POSITIVE_INFINITY;
            if (error <= Math.max(1.2, best.spread * 3) && margin >= .65) return best.floor;
        }
        int levels = (int) Math.copySign(Math.round(Math.abs(sample.height / 3)), sample.height);
        return Math.max(-10, Math.min(30, sample.reference + levels));
    }

    static Integer floorIndex(String value) {
        String text = value.trim().toUpperCase(Locale.ROOT).replace(" ", "");
        if (List.of("G", "GF", "地下").contains(text)) return 0;
        if (text.equals("LG")) return -1;
        var basement = BASEMENT.matcher(text);
        var above = ABOVE.matcher(text);
        int number;
        if (basement.matches()) number = -Integer.parseInt(basement.group(1));
        else if (above.matches()) number = Integer.parseInt(above.group(1));
        else if (text.matches("-[0-9]{1,2}")) number = Integer.parseInt(text);
        else return null;
        return number >= -10 && number <= 30 ? number : null;
    }

    static String label(int floor) { return floor < 0 ? "B" + -floor : floor == 0 ? "G" : floor + "F"; }

    private static double median(List<Double> data) {
        List<Double> values = data.stream().sorted().toList();
        int i = values.size() / 2;
        return values.size() % 2 == 0 ? (values.get(i - 1) + values.get(i)) / 2 : values.get(i);
    }
}
