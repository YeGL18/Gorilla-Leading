package com.gorilla.leading;

import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.accessibility.AccessibilityNodeInfo;

import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.List;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public final class ParkingBoundaryUiTest {
    @Test public void drawsValidBoundaryAndCancelsLaterEdits() throws Exception {
        var app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        ParkingMemory memory = ParkingMemory.shared(app);
        ParkingMemory.Snapshot before = memory.snapshot();
        try {
            memory.restore(new ParkingMemory.Snapshot(List.of(), before.theme(), before.language()));
            ParkingMemory.Entry entry = memory.park(new ParkingMemory.Point(22.318, 114.17), "Boundary fixture", "B2", "T12");
            try (ActivityScenario<MainActivity> screen = ActivityScenario.launch(MainActivity.class)) {
                tap("Parking memory", "泊車記憶");
                tap("Parking area", "停車場範圍");
                tap("Draw parking boundary", "繪製停車場範圍");
                assertFalse(node("Done", "完成").isEnabled());
                tap("Add point", "加點");
                pan(screen, 1, 0);
                tap("Add point", "加點");
                pan(screen, 0, 1);
                tap("Add point", "加點");
                pan(screen, -1, 0);
                tap("Add point", "加點");
                tap("Undo", "復原");
                tap("Add point", "加點");
                assertTrue("Valid boundary should enable Done", node("Done", "完成").isEnabled());
                tap("Done", "完成");
                node("Best route", "最佳路線");
                var boundary = memory.areaFor(entry.id()).boundary();
                assertEquals(4, boundary.size());
                assertTrue(ParkingArea.valid(boundary));

                tap("Parking memory", "泊車記憶");
                tap("Parking area", "停車場範圍");
                tap("Draw parking boundary", "繪製停車場範圍");
                tap("Add point", "加點");
                tap("Cancel", "取消");
                assertEquals(boundary, memory.areaFor(entry.id()).boundary());
            }
        } finally {
            memory.restore(before);
        }
    }

    private static void pan(ActivityScenario<MainActivity> screen, int horizontal, int vertical) {
        screen.onActivity(activity -> {
            StreetMap map = findMap(activity.getWindow().getDecorView());
            assertNotNull(map);
            float x = map.getWidth() / 4f, y = map.getHeight() / 3f, step = map.getWidth() / 48f;
            long down = SystemClock.uptimeMillis() - 200;
            for (int i = 0; i <= 8; i++) {
                int action = i == 0 ? MotionEvent.ACTION_DOWN : i == 8 ? MotionEvent.ACTION_UP : MotionEvent.ACTION_MOVE;
                MotionEvent event = MotionEvent.obtain(down, down + i * 24, action, x + horizontal * step * i, y + vertical * step * i, 0);
                event.setSource(android.view.InputDevice.SOURCE_TOUCHSCREEN);
                assertTrue(map.dispatchTouchEvent(event));
                event.recycle();
            }
        });
    }

    private static StreetMap findMap(View view) {
        if (view instanceof StreetMap map && map.isShown()) return map;
        if (view instanceof ViewGroup group) for (int i = 0; i < group.getChildCount(); i++) {
            StreetMap map = findMap(group.getChildAt(i));
            if (map != null) return map;
        }
        return null;
    }

    private static void tap(String... names) {
        AccessibilityNodeInfo candidate = node(names);
        while (candidate != null && !candidate.isClickable()) candidate = candidate.getParent();
        assertNotNull(List.of(names).toString(), candidate);
        assertTrue(List.of(names).toString(), candidate.performAction(AccessibilityNodeInfo.ACTION_CLICK));
    }

    private static AccessibilityNodeInfo node(String... names) {
        var automation = InstrumentationRegistry.getInstrumentation().getUiAutomation();
        long end = SystemClock.uptimeMillis() + 12_000;
        do {
            AccessibilityNodeInfo result = find(automation.getRootInActiveWindow(), names);
            if (result != null) return result;
            SystemClock.sleep(125);
        } while (SystemClock.uptimeMillis() < end);
        throw new AssertionError("Missing " + List.of(names));
    }

    private static AccessibilityNodeInfo find(AccessibilityNodeInfo node, String[] names) {
        if (node == null) return null;
        if (node.isVisibleToUser()) for (String label : names) {
            if (label.equals(String.valueOf(node.getText())) || label.equals(String.valueOf(node.getContentDescription()))) return node;
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo result = find(node.getChild(i), names);
            if (result != null) return result;
        }
        return null;
    }
}
