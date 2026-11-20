package com.gorilla.leading;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.GradientDrawable;
import android.widget.Button;

final class GpsBadge extends Button {
    private final Paint glow = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final GradientDrawable dot = new GradientDrawable();
    private final int dotSize;
    private final int dotOffset;
    private int tint;
    private float pulse = 1;
    private ValueAnimator animation;

    GpsBadge(Context context) {
        super(context);
        dotSize = Ui.dp(context, 8);
        dotOffset = Ui.dp(context, 14);
        dot.setShape(GradientDrawable.OVAL);
        dot.setBounds(0, 0, dotSize, dotSize);
        setCompoundDrawablePadding(Ui.dp(context, 7));
        setPaddingRelative(dotOffset, 0, Ui.dp(context, 14), 0);
        setAllCaps(false);
        setTextSize(12);
        setSingleLine(true);
        setStateListAnimator(null);
        setMinimumHeight(0);
        setMinHeight(0);
        setEllipsize(android.text.TextUtils.TruncateAt.END);
    }

    void show(String title, int color, boolean mapDetails) {
        if (!android.text.TextUtils.equals(getText(), title)) setText(title);
        if (mapDetails) {
            var current = getCompoundDrawablesRelative()[0];
            if (current != null && current != dot) return;
            if (animation != null) animation.cancel();
            pulse = 1;
            var icon = Ui.icon(getContext(), R.drawable.ic_layers, getCurrentTextColor());
            if (icon != null) icon.setBounds(0, 0, Ui.dp(getContext(), 14), Ui.dp(getContext(), 14));
            setCompoundDrawablesRelative(icon, null, null, null);
            return;
        }
        if (getCompoundDrawablesRelative()[0] != dot) setCompoundDrawablesRelative(dot, null, null, null);
        if (tint == color) return;
        boolean animate = tint != 0 && isShown() && ValueAnimator.areAnimatorsEnabled();
        tint = color;
        dot.setColor(color);
        if (!animate) return;
        if (animation != null) animation.cancel();
        animation = ValueAnimator.ofFloat(0, 1);
        animation.setDuration(650);
        animation.setInterpolator(new android.view.animation.DecelerateInterpolator());
        animation.addUpdateListener(value -> {
            pulse = (float) value.getAnimatedValue();
            invalidate();
        });
        animation.start();
    }

    @Override protected void onDraw(Canvas canvas) {
        if (pulse < 1) {
            float x = dotOffset + dotSize / 2f;
            if (getLayoutDirection() == LAYOUT_DIRECTION_RTL) x = getWidth() - x;
            glow.setColor(tint);
            glow.setAlpha((int) ((1 - pulse) * 76));
            canvas.drawCircle(x, getHeight() / 2f, dotSize / 2f + pulse * getWidth(), glow);
        }
        super.onDraw(canvas);
    }
}
