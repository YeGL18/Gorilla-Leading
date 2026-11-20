package com.gorilla.leading;

import android.os.SystemClock;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;
import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import java.lang.reflect.Field;
import org.junit.Test;
import org.junit.runner.RunWith;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

@RunWith(AndroidJUnit4.class)
public class AddressCapsuleUiTest {
    private record Bounds(int x, int y, int width, int height) {
        int bottom() { return y + height; }
    }

    @Test public void followsVerticalDragAndKeepsItsBottomAnchor() {
        try (ActivityScenario<MainActivity> scenario = ActivityScenario.launch(MainActivity.class)) {
            var automation = InstrumentationRegistry.getInstrumentation().getUiAutomation();
            InstrumentationRegistry.getInstrumentation().waitForIdleSync();
            Bounds open = bounds(scenario);
            int[] scale = new int[1];
            scenario.onActivity(activity -> scale[0] = Ui.dp(activity, 64));

            long now = SystemClock.uptimeMillis();
            int x = open.x() + open.width() / 2, y = open.bottom() - scale[0] / 3;
            assertTrue(send(automation, now, MotionEvent.ACTION_DOWN, x, y));
            assertTrue(send(automation, now, MotionEvent.ACTION_MOVE, x, y + scale[0] / 2));
            assertTrue(send(automation, now, MotionEvent.ACTION_MOVE, x, y + scale[0]));
            SystemClock.sleep(100);
            Bounds dragging = bounds(scenario);
            assertTrue("Height changes before release", dragging.height() < open.height());
            assertEquals("Bottom edge stays anchored", open.bottom(), dragging.bottom(), 2);
            assertTrue(send(automation, now, MotionEvent.ACTION_UP, x, y + scale[0]));
            SystemClock.sleep(450);
            Bounds compact = bounds(scenario);
            assertTrue(compact.height() < dragging.height());
            assertTrue(compact.width() < open.width());

            now = SystemClock.uptimeMillis();
            x = compact.x() + compact.width() / 2;
            y = compact.y() + compact.height() / 2;
            assertTrue(send(automation, now, MotionEvent.ACTION_DOWN, x, y));
            assertTrue(send(automation, now, MotionEvent.ACTION_MOVE, x, y - scale[0] / 2));
            assertTrue(send(automation, now, MotionEvent.ACTION_MOVE, x, y - scale[0]));
            assertTrue(send(automation, now, MotionEvent.ACTION_UP, x, y - scale[0]));
            SystemClock.sleep(520);
            Bounds expanded = bounds(scenario);
            assertEquals(open.height(), expanded.height(), 2);
            assertEquals(open.bottom(), expanded.bottom(), 2);
        }
    }

    private static boolean send(android.app.UiAutomation automation, long start, int action, int x, int y) {
        MotionEvent event = MotionEvent.obtain(start, SystemClock.uptimeMillis(), action, x, y, 0);
        event.setSource(InputDevice.SOURCE_TOUCHSCREEN);
        try { return automation.injectInputEvent(event, true); }
        finally { event.recycle(); }
    }

    private static Bounds bounds(ActivityScenario<MainActivity> scenario) {
        Bounds[] result = new Bounds[1];
        scenario.onActivity(activity -> {
            try {
                Field driving = MainActivity.class.getDeclaredField("driving");
                driving.setAccessible(true);
                Field capsule = DrivingHome.class.getDeclaredField("addressCapsule");
                capsule.setAccessible(true);
                View view = (View) capsule.get(driving.get(activity));
                int[] position = new int[2];
                view.getLocationOnScreen(position);
                result[0] = new Bounds(position[0], position[1], view.getWidth(), view.getHeight());
            } catch (ReflectiveOperationException error) {
                throw new AssertionError(error);
            }
        });
        return result[0];
    }
}
