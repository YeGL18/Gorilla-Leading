package com.gorilla.leading;

import android.content.Context;

import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class SwiftStrings {
    static final Map<String, String> LANGUAGES;
    private static final String STRING = "\"((?:\\\\.|[^\"\\\\])*)\"";
    private static final Pattern ITEM = Pattern.compile(STRING + "\\s*=\\s*" + STRING + "\\s*;", Pattern.DOTALL);

    static {
        Map<String, String> names = new LinkedHashMap<>();
        names.put("system", "System");
        names.put("yue", "廣東話");
        names.put("zh-Hant", "繁體中文");
        names.put("zh-Hans", "简体中文");
        names.put("en", "English");
        names.put("ja", "日本語");
        names.put("ko", "한국어");
        names.put("fr", "Français");
        names.put("de", "Deutsch");
        names.put("es", "Español");
        names.put("pt", "Português");
        names.put("it", "Italiano");
        names.put("nl", "Nederlands");
        names.put("pl", "Polski");
        names.put("tr", "Türkçe");
        names.put("ru", "Русский");
        names.put("uk", "Українська");
        names.put("id", "Bahasa Indonesia");
        names.put("ms", "Bahasa Melayu");
        names.put("th", "ไทย");
        names.put("vi", "Tiếng Việt");
        LANGUAGES = Collections.unmodifiableMap(names);
    }

    private final String code;
    private final Map<String, String> selected;
    private final Map<String, String> aliases = new LinkedHashMap<>();

    SwiftStrings(Context context, String preference) {
        code = preference.equals("system") ? system(context) : preference;
        if (code.equals("en") || code.equals("yue")) {
            selected = Map.of();
            return;
        }
        selected = read(context, code);
        for (String language : new String[]{"en", "yue", "zh-Hant"}) {
            for (var entry : read(context, language).entrySet()) {
                aliases.putIfAbsent(entry.getValue().toLowerCase(Locale.ROOT), entry.getKey());
            }
        }
    }

    Locale locale() { return Locale.forLanguageTag(code); }
    boolean chinese() { return code.startsWith("zh") || code.equals("yue"); }

    String translate(String zh, String en) {
        if (code.equals("yue")) return zh;
        if (code.equals("en")) return en;
        String value = lookup(zh);
        if (value == null) value = lookup(en);
        // Different languages can use different format signatures in the Swift catalog.
        if (value != null && !value.contains("%") && !en.contains("%") && !zh.contains("%")) return value;
        return chinese() ? zh : en;
    }

    private String lookup(String value) {
        String direct = selected.get(value);
        if (direct != null) return direct;
        return selected.get(aliases.get(value.toLowerCase(Locale.ROOT)));
    }

    private static String system(Context context) {
        var locale = context.getResources().getConfiguration().getLocales().get(0);
        String language = locale.getLanguage();
        if (language.equals("zh")) {
            String country = locale.getCountry(), script = locale.getScript();
            return script.equals("Hant") || country.equals("HK") || country.equals("MO") || country.equals("TW")
                ? "zh-Hant" : "zh-Hans";
        }
        return LANGUAGES.containsKey(language) ? language : "en";
    }

    private static Map<String, String> read(Context context, String code) {
        Map<String, String> values = new LinkedHashMap<>();
        try (var input = context.getAssets().open("Localization/" + code + ".lproj/Localizable.strings")) {
            String strings = new String(ParkingMemory.readBounded(input, 1_000_000), StandardCharsets.UTF_8);
            Matcher matches = ITEM.matcher(strings);
            while (matches.find()) values.put(unescape(matches.group(1)), unescape(matches.group(2)));
        } catch (java.io.IOException ignored) {}
        return values;
    }

    private static String unescape(String input) {
        StringBuilder value = new StringBuilder();
        for (int i = 0; i < input.length(); i++) {
            char next = input.charAt(i);
            if (next == '\\' && i + 1 < input.length()) {
                char literal = input.charAt(++i);
                next = switch (literal) {
                    case 'n' -> '\n';
                    case 'r' -> '\r';
                    case 't' -> '\t';
                    default -> literal;
                };
            }
            value.append(next);
        }
        return value.toString();
    }
}
