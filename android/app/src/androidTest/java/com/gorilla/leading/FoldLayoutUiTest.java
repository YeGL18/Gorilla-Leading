package com.gorilla.leading;

import android.graphics.Rect;
import android.os.SystemClock;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;

import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.window.layout.FoldingFeature;
import androidx.window.layout.WindowLayoutInfo;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public final class FoldLayoutUiTest {
    @Test public void separatesMapAndParkingControlsAtTheTabletopHinge() {
        try (ActivityScenario<MainActivity> scenario = ActivityScenario.launch(MainActivity.class)) {
            SystemClock.sleep(650);
            AtomicInteger hinge = new AtomicInteger();
            scenario.onActivity(activity -> {
                View decor = activity.getWindow().getDecorView();
                hinge.set(decor.getHeight() / 2);
                Rect bounds = new Rect(0, hinge.get(), decor.getWidth(), hinge.get() + 12);
                activity.onWindowLayoutInfo(new WindowLayoutInfo(List.of(new FoldingFeature() {
                    @Override public Rect getBounds() { return bounds; }
                    @Override public boolean isSeparating() { return true; }
                    @Override public OcclusionType getOcclusionType() { return OcclusionType.FULL; }
                    @Override public Orientation getOrientation() { return Orientation.HORIZONTAL; }
                    @Override public State getState() { return State.HALF_OPENED; }
                })));
            });
            SystemClock.sleep(450);
            scenario.onActivity(activity -> {
                View decor = activity.getWindow().getDecorView();
                View map = find(decor, view -> view instanceof StreetMap && view.isShown());
                View route = find(decor, view -> view instanceof TextView text && view.isShown()
                    && List.of("Best route", "最佳路線").contains(text.getText().toString()));
                assertNotNull(map);
                assertNotNull(route);
                int[] xy = new int[2];
                map.getLocationInWindow(xy);
                assertTrue("Map must stay above hinge", xy[1] + map.getHeight() <= hinge.get());
                route.getLocationInWindow(xy);
                assertTrue("Parking controls must stay below hinge", xy[1] >= hinge.get() + 12);
                View settings = find(decor, view -> view.isShown()
                    && List.of("Settings", "設定").contains(String.valueOf(view.getContentDescription())));
                assertNotNull(settings);
                assertTrue(settings.performClick());
            });
            SystemClock.sleep(450);
            scenario.onActivity(activity -> {
                View decor = activity.getWindow().getDecorView();
                View areas = find(decor, view -> view instanceof TextView text && view.isShown()
                    && List.of("My car Bluetooth", "My Car Bluetooth", "我嘅車藍牙").contains(text.getText().toString()));
                assertNotNull(areas);
                int[] xy = new int[2];
                areas.getLocationInWindow(xy);
                assertTrue("Settings must stay below hinge", xy[1] >= hinge.get() + 12);
                activity.getOnBackPressedDispatcher().onBackPressed();
            });
            SystemClock.sleep(450);
            scenario.onActivity(activity -> assertNotNull(find(activity.getWindow().getDecorView(),
                view -> view instanceof StreetMap && view.isShown())));
        }
    }

    private static View find(View view, java.util.function.Predicate<View> condition) {
        if (condition.test(view)) return view;
        if (view instanceof ViewGroup group) {
            for (int i = 0; i < group.getChildCount(); i++) {
                View result = find(group.getChildAt(i), condition);
                if (result != null) return result;
            }
        }
        return null;
    }
}
