package com.gorilla.leading;

import java.time.LocalTime;

record DrivingPalette(String key, int top, int bottom, int[] orbs, float opacity) {
    private static final int[][] PRESETS = {
        {0xbebc3f, 0x5caeb7, 0x0098ff}, {0xf6b44d, 0xd77159, 0x5c80bb}, {0x9bf783, 0x4ba890, 0x6ed2b9},
        {0x99e695, 0x69a0c5, 0x68dacf}, {0x97d5ab, 0x69a1d1, 0xcfd898}
    };

    static DrivingPalette pick(String group, boolean dark, int preset) {
        return switch (group) {
            case "dark" -> new DrivingPalette("dark", 0xff070b11, 0xff141e2a, new int[0], 0);
            case "f" -> new DrivingPalette("f", 0xff000000, 0xff0b0f15, new int[0], 0);
            case "concept" -> new DrivingPalette("concept", 0xff0d0b0e, 0xff00172d,
                new int[]{0xef363b, 0xddd11b, 0x00172d}, .44f);
            case "time" -> time(LocalTime.now());
            default -> {
                int slot = Math.min(PRESETS.length - 1, Math.max(0, preset));
                yield new DrivingPalette("classic-" + dark + "-" + slot, dark ? 0xff161e29 : 0xfff4f7f8,
                    dark ? 0xff111824 : 0xffe4eaec, PRESETS[slot], dark ? .18f : .315f);
            }
        };
    }

    private static DrivingPalette time(LocalTime now) {
        int hour = now.getHour();
        if (hour < 5 || hour >= 20) return phase("night", 0x1a1e2e, 0x252d40, 0x1b2234);
        if (hour < 6) return phase("dawn", 0x474a4f, 0x927f6b, 0x5b595b);
        if (hour < 7) return phase("sunrise", 0x706d68, 0xdcac70, 0x827869);
        if (hour < 12) return phase("morning", 0x83a3c3, 0xeedfad, 0xd7c4af);
        if (hour < 17) return phase("afternoon", 0x87a3c7, 0xe7d3ca, 0xe6a77b);
        if (hour < 19) return phase("sunset", 0x9d809a, 0xf0d6ca, 0xf79d6c);
        return phase("dusk", 0x453948, 0x926361, 0x5c4552);
    }

    private static DrivingPalette phase(String key, int top, int bottom, int light) {
        return new DrivingPalette(key, 0xff000000 | top, 0xff000000 | bottom, new int[]{light, bottom, top}, .38f);
    }
}
