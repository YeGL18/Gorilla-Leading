package com.gorilla.leading;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

final class BinaryPlist {
    static final long COCOA_EPOCH_MILLIS = 978_307_200_000L;
    private static final int MAX_OBJECTS = 500_000;
    private final byte[] bytes;
    private final int[] offsets;
    private final int refSize, table;
    private final Map<Integer, Object> decoded = new HashMap<>();
    private final boolean[] visiting;
    private final int root;

    private record Size(int count, int start) {}

    static boolean matches(byte[] data) {
        return data.length >= 40 && new String(data, 0, 8, StandardCharsets.US_ASCII).equals("bplist00");
    }

    static Map<String, Object> read(byte[] data) throws IOException {
        return dictionary(new BinaryPlist(data).object());
    }

    private BinaryPlist(byte[] data) throws IOException {
        if (!matches(data)) throw new IOException("Binary property list expected");
        bytes = data;
        int trailer = data.length - 32;
        int offsetSize = bytes[trailer + 6] & 0xff;
        refSize = bytes[trailer + 7] & 0xff;
        int count = bounded(number(trailer + 8, 8), MAX_OBJECTS);
        root = bounded(number(trailer + 16, 8), count - 1);
        table = bounded(number(trailer + 24, 8), trailer);
        if (offsetSize < 1 || offsetSize > 8 || refSize < 1 || refSize > 8 || table < 8
            || (long) count * offsetSize > trailer - table) throw new IOException("Invalid plist index");
        offsets = new int[count];
        visiting = new boolean[count];
        for (int i = 0; i < count; i++) {
            offsets[i] = bounded(number(table + i * offsetSize, offsetSize), table - 1);
            if (offsets[i] < 8) throw new IOException("Invalid plist offset");
        }
    }

    private Object object() throws IOException { return decode(root, 0); }

    private Object decode(int id, int depth) throws IOException {
        if (depth > 32 || visiting[id]) throw new IOException("Invalid property-list nesting");
        if (decoded.containsKey(id)) return decoded.get(id);
        visiting[id] = true;
        int offset = offsets[id];
        int marker = bytes[offset] & 0xff, kind = marker >>> 4, length = marker & 15;
        int start = offset + 1;
        Object result = switch (kind) {
            case 0 -> switch (length) {
                case 0 -> null;
                case 8 -> Boolean.FALSE;
                case 9 -> Boolean.TRUE;
                default -> throw new IOException("Unsupported plist value");
            };
            case 1 -> {
                if (length > 3) throw new IOException("Integer too large");
                int count = 1 << length;
                range(start, count);
                yield number(start, count);
            }
            case 2 -> {
                if (length != 2 && length != 3) throw new IOException("Invalid plist real");
                int count = 1 << length;
                range(start, count);
                yield length == 2 ? (double) Float.intBitsToFloat((int) number(start, count))
                    : Double.longBitsToDouble(number(start, count));
            }
            case 3 -> {
                if (length != 3) throw new IOException("Invalid plist date");
                range(start, 8);
                double seconds = Double.longBitsToDouble(number(start, 8));
                if (!Double.isFinite(seconds) || Math.abs(seconds) > 1e12) throw new IOException("Invalid plist date");
                yield Instant.ofEpochMilli(COCOA_EPOCH_MILLIS + Math.round(seconds * 1000));
            }
            case 4, 5, 6, 7 -> {
                Size size = size(length, start);
                int units = size.count * (kind == 6 ? 2 : 1);
                range(size.start, units);
                if (kind == 4) yield java.util.Arrays.copyOfRange(bytes, size.start, size.start + units);
                yield new String(bytes, size.start, units, kind == 6 ? StandardCharsets.UTF_16BE : StandardCharsets.UTF_8);
            }
            case 10 -> {
                Size size = size(length, start);
                references(size, 1);
                List<Object> items = new ArrayList<>();
                for (int i = 0; i < size.count; i++) items.add(decode(ref(size.start + i * refSize), depth + 1));
                yield items;
            }
            case 13 -> {
                Size size = size(length, start);
                references(size, 2);
                Map<String, Object> dictionary = new LinkedHashMap<>();
                for (int i = 0; i < size.count; i++) {
                    Object key = decode(ref(size.start + i * refSize), depth + 1);
                    if (!(key instanceof String string) || dictionary.containsKey(string)) throw new IOException("Invalid plist key");
                    dictionary.put(string, decode(ref(size.start + (i + size.count) * refSize), depth + 1));
                }
                yield dictionary;
            }
            default -> throw new IOException("Unsupported plist object");
        };
        visiting[id] = false;
        decoded.put(id, result);
        return result;
    }

    private void references(Size size, int copies) throws IOException {
        if (size.count > MAX_OBJECTS) throw new IOException("Too many references");
        range(size.start, size.count * refSize * copies);
    }

    private int ref(int at) throws IOException { return bounded(number(at, refSize), offsets.length - 1); }

    private Size size(int length, int start) throws IOException {
        if (length < 15) return new Size(length, start);
        range(start, 1);
        int marker = bytes[start] & 0xff;
        if ((marker >>> 4) != 1 || (marker & 15) > 3) throw new IOException("Invalid plist length");
        int width = 1 << (marker & 15);
        range(start + 1, width);
        return new Size(bounded(number(start + 1, width), table), start + 1 + width);
    }

    private void range(int offset, int size) throws IOException {
        if (offset < 8 || size < 0 || offset > table - size) throw new IOException("Truncated plist object");
    }

    private long number(int offset, int count) throws IOException {
        if (count < 1 || count > 8 || offset < 0 || offset > bytes.length - count) throw new IOException("Invalid plist integer");
        long result = 0;
        for (int i = 0; i < count; i++) result = (result << 8) | (bytes[offset + i] & 0xff);
        return result;
    }

    private static int bounded(long number, int max) throws IOException {
        if (number < 0 || number > max) throw new IOException("Plist value outside bounds");
        return (int) number;
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> dictionary(Object value) throws IOException {
        if (!(value instanceof Map<?, ?>)) throw new IOException("Property-list dictionary expected");
        return (Map<String, Object>) value;
    }
}
