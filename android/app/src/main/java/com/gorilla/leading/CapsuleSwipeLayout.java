package com.gorilla.leading;

import android.content.Context;
import android.view.MotionEvent;
import android.widget.LinearLayout;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;

final class CapsuleSwipeLayout extends LinearLayout {
    interface Swipe {
        void move(float distance);
        void finish(float distance, float projected);
    }

    private final BooleanSupplier eligible;
    private final Consumer<Integer> layOutAddress;
    private final Swipe swipe;
    private float startX, startY, previousY, speed;
    private long previousTime;
    private boolean watching, dragging;
    private int animatedHeight;

    CapsuleSwipeLayout(Context context, BooleanSupplier eligible, Consumer<Integer> layOutAddress, Swipe swipe) {
        super(context);
        this.eligible = eligible;
        this.layOutAddress = layOutAddress;
        this.swipe = swipe;
        setOrientation(VERTICAL);
        setClipChildren(true);
    }

    void animatedHeight(int height) { animatedHeight = height; }

    @Override protected void onMeasure(int width, int height) {
        if (animatedHeight == 0) {
            super.onMeasure(width, height);
        } else {
            super.onMeasure(width, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED));
            setMeasuredDimension(getMeasuredWidth(), animatedHeight);
        }
    }

    @Override protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
        super.onLayout(changed, left, top, right, bottom);
        layOutAddress.accept(animatedHeight);
    }

    @Override public boolean onInterceptTouchEvent(MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN -> begin(event);
            case MotionEvent.ACTION_MOVE -> {
                if (shouldDrag(event)) return true;
            }
            case MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> watching = false;
            default -> {}
        }
        return super.onInterceptTouchEvent(event);
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN -> {
                begin(event);
                return watching || super.onTouchEvent(event);
            }
            case MotionEvent.ACTION_MOVE -> {
                if (!dragging && !shouldDrag(event)) return watching;
                float y = event.getRawY();
                long time = event.getEventTime();
                if (time > previousTime && y != previousY) {
                    speed = (y - previousY) * 1000 / (time - previousTime);
                    previousY = y;
                    previousTime = time;
                }
                swipe.move(y - startY);
                return true;
            }
            case MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> {
                if (dragging) {
                    boolean released = event.getActionMasked() == MotionEvent.ACTION_UP;
                    float distance = released ? event.getRawY() - startY : 0;
                    float projected = released && event.getEventTime() - previousTime < 120 ? distance + speed * .18f : distance;
                    swipe.finish(distance, projected);
                    watching = dragging = false;
                    return true;
                }
                watching = false;
            }
            default -> {}
        }
        return super.onTouchEvent(event);
    }

    private void begin(MotionEvent event) {
        watching = eligible.getAsBoolean();
        dragging = false;
        startX = event.getRawX();
        startY = previousY = event.getRawY();
        previousTime = event.getEventTime();
        speed = 0;
    }

    private boolean shouldDrag(MotionEvent event) {
        if (!watching || !eligible.getAsBoolean()) return false;
        float dx = Math.abs(event.getRawX() - startX), dy = Math.abs(event.getRawY() - startY);
        if (Math.max(dx, dy) < Ui.dp(getContext(), 10)) return false;
        if (dx >= dy) {
            watching = false;
            return false;
        }
        dragging = true;
        return true;
    }
}
