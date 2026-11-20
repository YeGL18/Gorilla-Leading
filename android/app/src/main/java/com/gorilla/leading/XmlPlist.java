package com.gorilla.leading;

import android.util.Base64;
import android.util.Xml;

import org.xmlpull.v1.XmlPullParser;
import org.xmlpull.v1.XmlPullParserException;
import org.xmlpull.v1.XmlSerializer;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

final class XmlPlist {
    private XmlPlist() {}

    static byte[] write(Map<String, ?> root) throws IOException {
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        XmlSerializer xml = Xml.newSerializer();
        xml.setOutput(output, "UTF-8");
        xml.startDocument("UTF-8", null);
        xml.startTag(null, "plist");
        xml.attribute(null, "version", "1.0");
        writeValue(xml, root);
        xml.endTag(null, "plist");
        xml.endDocument();
        return output.toByteArray();
    }

    private static void writeValue(XmlSerializer xml, Object value) throws IOException {
        if (value instanceof Map<?, ?> map) {
            xml.startTag(null, "dict");
            for (var entry : map.entrySet()) {
                text(xml, "key", (String) entry.getKey());
                writeValue(xml, entry.getValue());
            }
            xml.endTag(null, "dict");
        } else if (value instanceof List<?> list) {
            xml.startTag(null, "array");
            for (Object item : list) writeValue(xml, item);
            xml.endTag(null, "array");
        } else if (value instanceof Boolean bool) {
            String tag = bool ? "true" : "false";
            xml.startTag(null, tag).endTag(null, tag);
        } else if (value instanceof byte[] bytes) text(xml, "data", Base64.encodeToString(bytes, Base64.NO_WRAP));
        else if (value instanceof Instant date) text(xml, "date", date.truncatedTo(java.time.temporal.ChronoUnit.SECONDS).toString());
        else if (value instanceof Float || value instanceof Double) text(xml, "real", value.toString());
        else if (value instanceof Number number) text(xml, "integer", Long.toString(number.longValue()));
        else if (value instanceof String string) text(xml, "string", string);
        else throw new IOException("Unsupported XML plist value");
    }

    private static void text(XmlSerializer xml, String tag, String value) throws IOException {
        xml.startTag(null, tag).text(value).endTag(null, tag);
    }

    @SuppressWarnings("unchecked")
    static Map<String, Object> read(byte[] bytes) throws IOException {
        try {
            XmlPullParser xml = Xml.newPullParser();
            xml.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false);
            xml.setInput(new ByteArrayInputStream(bytes), null);
            xml.nextTag();
            xml.require(XmlPullParser.START_TAG, null, "plist");
            xml.nextTag();
            Object value = readValue(xml, 0);
            xml.nextTag();
            xml.require(XmlPullParser.END_TAG, null, "plist");
            if (!(value instanceof Map<?, ?>)) throw new IOException("Dictionary expected");
            return (Map<String, Object>) value;
        } catch (XmlPullParserException | RuntimeException error) {
            throw new IOException("Invalid XML property list", error);
        }
    }

    private static Object readValue(XmlPullParser xml, int depth) throws IOException, XmlPullParserException {
        if (depth > 32 || xml.getEventType() != XmlPullParser.START_TAG) throw new IOException("Invalid XML nesting");
        return switch (xml.getName()) {
            case "dict" -> {
                var result = new LinkedHashMap<String, Object>();
                while (xml.nextTag() == XmlPullParser.START_TAG) {
                    xml.require(XmlPullParser.START_TAG, null, "key");
                    String key = xml.nextText();
                    if (result.containsKey(key) || result.size() >= 500_000) throw new IOException("Invalid plist key");
                    xml.nextTag();
                    result.put(key, readValue(xml, depth + 1));
                }
                xml.require(XmlPullParser.END_TAG, null, "dict");
                yield result;
            }
            case "array" -> {
                var result = new ArrayList<>();
                while (xml.nextTag() == XmlPullParser.START_TAG) {
                    if (result.size() >= 500_000) throw new IOException("Too many XML values");
                    result.add(readValue(xml, depth + 1));
                }
                xml.require(XmlPullParser.END_TAG, null, "array");
                yield result;
            }
            case "data" -> Base64.decode(xml.nextText(), Base64.DEFAULT);
            case "string" -> xml.nextText();
            case "date" -> Instant.parse(xml.nextText());
            case "integer" -> Long.valueOf(xml.nextText());
            case "real" -> Double.valueOf(xml.nextText());
            case "true", "false" -> {
                boolean flag = "true".equals(xml.getName());
                if (!xml.nextText().isBlank()) throw new IOException("Invalid boolean");
                yield flag;
            }
            default -> throw new IOException("Unsupported XML property");
        };
    }
}
