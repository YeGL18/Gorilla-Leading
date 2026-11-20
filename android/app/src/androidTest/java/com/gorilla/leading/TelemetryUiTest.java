package com.gorilla.leading;

import android.os.Bundle;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;

import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.List;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public final class TelemetryUiTest {
    @Test public void dashboardReceivesLiveGameSpeedAndReturnsToGps() throws Exception {
        var instrumentation = InstrumentationRegistry.getInstrumentation();
        var options = JourneyStore.get(instrumentation.getTargetContext()).options();
        String previousHost = options.getString("acHost", "");
        boolean previouslyEnabled = options.getBoolean("acEnabled", false);
        options.edit().remove("acHost").remove("acEnabled").commit();
        try (Fixture fixture = new Fixture(); ActivityScenario<MainActivity> screen = ActivityScenario.launch(MainActivity.class)) {
            tap("Speed", "時速");
            tap("Computer telemetry", "電腦遙測");
            AccessibilityNodeInfo field = await("Computer IP or hostname", "電腦 IP 或主機名");
            Bundle input = new Bundle();
            input.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "127.0.0.1");
            assertTrue(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, input));
            tap("Connect Assetto Corsa", "連接 Assetto Corsa");
            await("Assetto Corsa");
            await("123");
            assertTrue(fixture.handshakes.get() > 0);
            assertTrue(fixture.subscriptions.get() > 0);
            tap("Game telemetry", "遊戲遙測");
            await("Synthetic Circuit");
            tap("Close", "關閉");
            tap("Computer telemetry", "電腦遙測");
            await("GPS", "GPS waiting", "等候 GPS");
        } finally {
            options.edit().putString("acHost", previousHost).putBoolean("acEnabled", previouslyEnabled).commit();
        }
    }

    private static void tap(String... names) {
        AccessibilityNodeInfo node = await(names);
        while (node != null && !node.isClickable()) node = node.getParent();
        assertNotNull("No clickable view for " + List.of(names), node);
        assertTrue("Could not click " + List.of(names), node.performAction(AccessibilityNodeInfo.ACTION_CLICK));
    }

    private static AccessibilityNodeInfo await(String... names) {
        var automation = InstrumentationRegistry.getInstrumentation().getUiAutomation();
        long end = SystemClock.uptimeMillis() + 12_000;
        do {
            AccessibilityNodeInfo node = find(automation.getRootInActiveWindow(), names);
            if (node != null) return node;
            SystemClock.sleep(160);
        } while (SystemClock.uptimeMillis() < end);
        throw new AssertionError("No visible view for " + List.of(names));
    }

    private static AccessibilityNodeInfo find(AccessibilityNodeInfo node, String[] names) {
        if (node == null) return null;
        if (node.isVisibleToUser()) for (String name : names) {
            CharSequence text = node.getText();
            if (name.contentEquals(node.getContentDescription() == null ? "" : node.getContentDescription())
                    || name.contentEquals(node.getHintText() == null ? "" : node.getHintText())
                    || (text != null && (name.equalsIgnoreCase(text.toString())
                    || text.toString().contains("\n" + name + " ")))) return node;
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo match = find(node.getChild(i), names);
            if (match != null) return match;
        }
        return null;
    }

    private static final class Fixture implements AutoCloseable {
        private final DatagramSocket server;
        final java.util.concurrent.atomic.AtomicInteger handshakes = new java.util.concurrent.atomic.AtomicInteger();
        final java.util.concurrent.atomic.AtomicInteger subscriptions = new java.util.concurrent.atomic.AtomicInteger();

        Fixture() throws Exception {
            server = new DatagramSocket(9996, InetAddress.getByName("127.0.0.1"));
            Thread worker = new Thread(this::listen, "telemetry-ui-test");
            worker.setDaemon(true);
            worker.start();
        }

        private void listen() {
            byte[] request = new byte[12];
            byte[] names = new byte[408], sample = new byte[328];
            writeName(names, 0, "Gorilla Test GT");
            writeName(names, 208, "Synthetic Circuit");
            writeName(names, 308, "GP");
            ByteBuffer.wrap(names).order(ByteOrder.LITTLE_ENDIAN).putInt(200, 4242).putInt(204, 1);
            sample[0] = 97;
            ByteBuffer.wrap(sample).order(ByteOrder.LITTLE_ENDIAN).putInt(4, 328).putFloat(8, 123)
                .putInt(40, 31245).putInt(44, 103725).putInt(48, 98765).putInt(52, 3).putFloat(68, 6415).putInt(76, 5);
            try {
                server.setSoTimeout(100);
                java.net.SocketAddress target = null;
                while (!server.isClosed()) {
                    try {
                        DatagramPacket incoming = new DatagramPacket(request, request.length);
                        server.receive(incoming);
                        int operation = ByteBuffer.wrap(request).order(ByteOrder.LITTLE_ENDIAN).getInt(8);
                        if (operation == 0) {
                            handshakes.incrementAndGet();
                            server.send(new DatagramPacket(names, names.length, incoming.getSocketAddress()));
                        }
                        if (operation == 1) {
                            subscriptions.incrementAndGet();
                            target = incoming.getSocketAddress();
                        }
                        if (operation == 3) target = null;
                    } catch (java.net.SocketTimeoutException ignored) {}
                    if (target != null) server.send(new DatagramPacket(sample, sample.length, target));
                }
            } catch (java.io.IOException ignored) {}
        }

        private static void writeName(byte[] bytes, int offset, String value) {
            byte[] data = value.getBytes(StandardCharsets.UTF_16LE);
            System.arraycopy(data, 0, bytes, offset, data.length);
        }

        @Override public void close() { server.close(); }
    }
}
