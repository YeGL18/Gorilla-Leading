package com.gorilla.leading;

import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Switch;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.PopupMenu;

import java.util.function.Consumer;
import java.util.function.IntConsumer;

final class SettingsList {
    private final DrivingHome home;
    private final LinearLayout body;
    private LinearLayout group;
    private final boolean sheet;

    SettingsList(DrivingHome home, LinearLayout body) {
        this(home, body, false);
    }

    SettingsList(DrivingHome home, LinearLayout body, boolean sheet) {
        this.home = home;
        this.body = body;
        this.sheet = sheet;
        body.setPadding(0, home.dp(8), 0, home.dp(12));
    }

    static int background(boolean dark) { return dark ? 0xff000000 : 0xfff2f2f7; }

    void group() { group(""); }

    void group(String title) {
        if (!title.isBlank()) {
            TextView label = home.label(title, 13, true);
            label.setTextColor(secondary());
            label.setPadding(home.dp(15), 0, home.dp(15), home.dp(7));
            body.addView(label);
        }
        group = home.column();
        group.setBackground(Ui.round(home.dp(24), home.dark() ? (sheet ? 0xff2c2c2e : 0xff1c1c1e) : 0xffffffff));
        group.setClipToOutline(true);
        var layout = new LinearLayout.LayoutParams(-1, -2);
        layout.bottomMargin = home.dp(21);
        body.addView(group, layout);
    }

    void row(String title, Runnable action) { row(title, "", 0, action); }

    void row(String title, String value, int icon, Runnable action) {
        addRow(group, title, value, icon, "›", action);
    }

    void destructive(String title, Runnable action) {
        TextView arrow = addRow(group, title, "", 0, "›", action);
        LinearLayout row = (LinearLayout) arrow.getParent();
        ((TextView) row.getChildAt(0)).setTextColor(home.dark() ? 0xffff858b : 0xffc32b3d);
    }

    void note(String text) {
        TextView label = home.label(text, 13, false);
        label.setTextColor(secondary());
        label.setPadding(home.dp(15), home.dp(11), home.dp(15), home.dp(11));
        group.addView(label);
    }

    void field(View field) {
        var layout = new LinearLayout.LayoutParams(-1, -2);
        layout.setMarginStart(home.dp(15));
        layout.setMarginEnd(home.dp(15));
        group.addView(field, layout);
    }

    void toggle(String title, boolean checked, Consumer<Boolean> changed) {
        divider(group);
        Switch control = new Switch(body.getContext());
        control.setText(title);
        control.setTextColor(home.dark() ? 0xfff5f7fc : Ui.INK);
        control.setTextSize(16);
        control.setMinimumHeight(home.dp(51));
        control.setPaddingRelative(home.dp(15), home.dp(7), home.dp(15), home.dp(7));
        control.setSwitchPadding(home.dp(12));
        control.setTrackTintList(new ColorStateList(
            new int[][]{{android.R.attr.state_checked}, {}},
            new int[]{0xff2787da, home.dark() ? 0xff5c5e68 : 0xffbfc1c9}));
        control.setThumbTintList(ColorStateList.valueOf(0xfffcfcff));
        control.setChecked(checked);
        control.setOnCheckedChangeListener((button, value) -> changed.accept(value));
        group.addView(control, new LinearLayout.LayoutParams(-1, -2));
    }

    void picker(String title, String[] titles, int initial, IntConsumer changed) {
        int[] current = {initial};
        TextView arrow = addRow(group, title, titles[initial], 0, "⌃", () -> {});
        LinearLayout row = (LinearLayout) arrow.getParent();
        TextView detail = (TextView) row.getChildAt(row.getChildCount() - 2);
        detail.setTextColor(home.dark() ? 0xffa9c7ff : 0xff246aab);
        row.setOnClickListener(view -> {
            PopupMenu popup = new PopupMenu(view.getContext(), detail, Gravity.END);
            for (int i = 0; i < titles.length; i++) popup.getMenu().add(1, i, i, titles[i]);
            popup.getMenu().setGroupCheckable(1, true, true);
            popup.getMenu().findItem(current[0]).setChecked(true);
            popup.setOnMenuItemClickListener(item -> {
                current[0] = item.getItemId();
                detail.setText(titles[current[0]]);
                changed.accept(current[0]);
                return true;
            });
            popup.show();
        });
    }

    void choices(String[] titles, int selected, IntConsumer changed) {
        divider(group);
        RadioGroup options = new RadioGroup(body.getContext());
        options.setOrientation(LinearLayout.VERTICAL);
        int[] ids = new int[titles.length];
        for (int i = 0; i < titles.length; i++) {
            RadioButton option = new RadioButton(body.getContext());
            ids[i] = View.generateViewId();
            option.setId(ids[i]);
            option.setText(titles[i]);
            option.setTextSize(16);
            option.setTextColor(home.dark() ? 0xfff5f7fc : Ui.INK);
            option.setMinimumHeight(home.dp(50));
            option.setPaddingRelative(home.dp(12), home.dp(6), home.dp(15), home.dp(6));
            option.setButtonTintList(new ColorStateList(
                new int[][]{{android.R.attr.state_checked}, {}},
                new int[]{home.dark() ? 0xffa9c7ff : 0xff246aab, secondary()}));
            options.addView(option, new RadioGroup.LayoutParams(-1, -2));
        }
        if (selected >= 0 && selected < ids.length) options.check(ids[selected]);
        options.setOnCheckedChangeListener((container, id) -> {
            for (int i = 0; i < ids.length; i++) {
                if (id == ids[i]) {
                    changed.accept(i);
                    return;
                }
            }
        });
        group.addView(options);
    }

    void disclosure(String title, Consumer<SettingsList> rows) {
        LinearLayout content = home.column();
        content.setVisibility(View.GONE);
        TextView arrow = addRow(group, title, "", 0, "›", () -> {
            boolean open = content.getVisibility() == View.VISIBLE;
            if (android.animation.ValueAnimator.areAnimatorsEnabled()) {
                var bounds = new android.transition.ChangeBounds();
                bounds.setDuration(190);
                bounds.setInterpolator(new android.view.animation.PathInterpolator(.2f, .7f, .2f, 1));
                android.transition.TransitionManager.beginDelayedTransition(body, bounds);
            }
            content.setVisibility(open ? View.GONE : View.VISIBLE);
        });
        content.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> arrow.setRotation(content.getVisibility() == View.VISIBLE ? 90 : 0));
        group.addView(content);
        SettingsList nested = new SettingsList(home, content);
        content.setPadding(home.dp(10), 0, home.dp(10), 0);
        nested.group = content;
        rows.accept(nested);
    }

    private TextView addRow(LinearLayout target, String title, String value, int icon, String symbol, Runnable action) {
        divider(target);
        LinearLayout row = home.row();
        row.setMinimumHeight(home.dp(51));
        row.setPaddingRelative(home.dp(15), home.dp(7), home.dp(14), home.dp(7));
        row.setBackground(new RippleDrawable(ColorStateList.valueOf(home.dark() ? 0x32ffffff : 0x16000000), null,
            Ui.round(0, 0xffffffff)));
        if (icon != 0) {
            ImageView image = new ImageView(body.getContext());
            image.setImageDrawable(Ui.icon(body.getContext(), icon, home.dark() ? 0xffa9c7ff : 0xff285771));
            var layout = new LinearLayout.LayoutParams(home.dp(21), home.dp(21));
            layout.setMarginEnd(home.dp(10));
            row.addView(image, layout);
        }
        TextView text = home.label(title, 16, false);
        row.addView(text, new LinearLayout.LayoutParams(0, -2, 1));
        if (!value.isBlank()) {
            TextView detail = home.label(value, 14, false);
            detail.setTextColor(secondary());
            detail.setPaddingRelative(home.dp(8), 0, home.dp(5), 0);
            row.addView(detail);
        }
        TextView arrow = home.label(symbol, 23, false);
        arrow.setGravity(Gravity.CENTER);
        arrow.setTextColor(secondary());
        arrow.setTypeface(Typeface.DEFAULT, Typeface.NORMAL);
        arrow.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        row.addView(arrow, new LinearLayout.LayoutParams(home.dp(24), -2));
        row.setOnClickListener(v -> action.run());
        target.addView(row);
        return arrow;
    }

    private void divider(LinearLayout target) {
        if (target.getChildCount() == 0 && target != body) return;
        View divider = new View(body.getContext());
        divider.setBackgroundColor(home.dark() ? 0xff373841 : 0xffe9e9ee);
        var line = new LinearLayout.LayoutParams(-1, Math.max(1, home.dp(.5f)));
        line.setMarginStart(home.dp(15));
        target.addView(divider, line);
    }

    private int secondary() { return home.dark() ? 0xffadb1bf : 0xff676b78; }
}
