package com.gorilla.leading;

import android.os.SystemClock;

import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;

final class AcTelemetry implements AutoCloseable {
    record Sample(double speed, double rpm, int gear, int current, int last, int best, int lap,
                  double throttle, double brake, double lateral, double longitudinal) {
        String gearName() { return gear == 0 ? "R" : gear == 1 ? "N" : Integer.toString(gear - 1); }
    }

    record Names(String car, String track, String configuration) {}
    record Reading(Sample sample, Names names, long at) {}

    private volatile Reading reading;
    private volatile String state = "idle";
    private volatile int generation;
    private volatile DatagramSocket socket;

    void connect(String host) {
        close();
        int id = generation;
        state = "waiting";
        Thread reader = new Thread(() -> run(host, id), "Gorilla-AC-UDP");
        reader.setDaemon(true);
        reader.start();
    }

    Reading reading() {
        Reading value = reading;
        return value != null && SystemClock.elapsedRealtime() - value.at < 3000 ? value : null;
    }

    String state() { return state; }

    private void run(String host, int id) {
        byte[] bytes = new byte[512];
        DatagramPacket packet = new DatagramPacket(bytes, bytes.length);
        try (DatagramSocket connection = new DatagramSocket()) {
            connection.connect(InetAddress.getByName(host), 9996);
            connection.setSoTimeout(550);
            if (id != generation) return;
            socket = connection;
            Names names = new Names("", "", "");
            long lastHello = 0, latest = 0;
            while (id == generation) {
                long now = SystemClock.elapsedRealtime();
                if (now - lastHello >= (now - latest > 3000 ? 2000 : 15_000) || lastHello == 0) {
                    send(connection, 0);
                    lastHello = now;
                }
                try {
                    packet.setLength(bytes.length);
                    connection.receive(packet);
                } catch (SocketTimeoutException e) {
                    continue;
                }
                if (id != generation) break;
                Names nextNames = names(bytes, packet.getLength());
                if (nextNames != null) {
                    names = nextNames;
                    send(connection, 1);
                    continue;
                }
                Sample sample = sample(bytes, packet.getLength());
                if (sample != null) {
                    latest = SystemClock.elapsedRealtime();
                    reading = new Reading(sample, names, latest);
                }
            }
        } catch (IOException | RuntimeException error) {
            if (id == generation) state = "error";
        } finally {
            if (id == generation) socket = null;
        }
    }

    private static void send(DatagramSocket socket, int op) throws IOException {
        byte[] bytes = command(op);
        socket.send(new DatagramPacket(bytes, bytes.length));
    }

    static byte[] command(int op) {
        return ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN).putInt(0).putInt(1).putInt(op).array();
    }

    static Sample sample(byte[] bytes, int length) {
        if (length != 328 || bytes[0] != 97) return null;
        ByteBuffer values = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
        if (values.getInt(4) != 328) return null;
        float speed = values.getFloat(8), rpm = values.getFloat(68);
        int gear = values.getInt(76);
        int current = values.getInt(40), last = values.getInt(44), best = values.getInt(48), lap = values.getInt(52);
        float throttle = values.getFloat(56), brake = values.getFloat(60);
        if (!(speed >= 0 && speed <= 1500 && rpm >= 0 && rpm <= 100000 && gear >= 0 && gear <= 20
            && current >= 0 && last >= 0 && best >= 0 && lap >= 0 && throttle >= 0 && throttle <= 1
            && brake >= 0 && brake <= 1)) return null;
        float lateral = values.getFloat(32), longitudinal = values.getFloat(36);
        return new Sample(speed, rpm, gear, current, last, best, lap, throttle, brake,
            Math.abs(lateral) <= 50 ? lateral : Double.NaN, Math.abs(longitudinal) <= 50 ? longitudinal : Double.NaN);
    }

    static Names names(byte[] bytes, int length) {
        if (length != 408) return null;
        ByteBuffer values = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
        if (values.getInt(200) != 4242 || values.getInt(204) != 1) return null;
        return new Names(text(bytes, 0), text(bytes, 208), text(bytes, 308));
    }

    private static String text(byte[] bytes, int start) {
        int end = start;
        while (end < start + 100 && (bytes[end] != 0 || bytes[end + 1] != 0)) end += 2;
        return new String(bytes, start, end - start, StandardCharsets.UTF_16LE).strip();
    }

    static String lapTime(int millis) {
        if (millis <= 0) return "—";
        return String.format(java.util.Locale.ROOT, "%d:%02d.%03d", millis / 60_000, millis / 1000 % 60, millis % 1000);
    }

    @Override public void close() {
        generation++;
        DatagramSocket old = socket;
        socket = null;
        if (old != null) {
            // DatagramSocket closes promptly, including while a receive is in flight.
            Thread goodbye = new Thread(() -> {
                try { send(old, 3); } catch (IOException ignored) {}
                finally { old.close(); }
            }, "Gorilla-AC-stop");
            goodbye.setDaemon(true);
            goodbye.start();
        }
        reading = null;
        state = "idle";
    }
}
