package com.gorilla.leading;

import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.Surface;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONArray;

import java.util.Locale;

final class SpeedDashboard implements SensorEventListener, AutoCloseable {
    private final MainActivity activity;
    private final DrivingHome home;
    private final SharedPreferences settings;
    private final SensorManager sensors;
    private final AcTelemetry telemetry = new AcTelemetry();
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Runnable frame = new Runnable() {
        @Override public void run() {
            render();
            if (visible) ui.postDelayed(this, settings.getBoolean("acEnabled", false) ? 34 : 85);
        }
    };

    private LinearLayout root, deck, tools, actionCard, speedCard, forceCard;
    private FrameLayout display;
    private TextView action, digits, unit, source, tracking;
    private Gauge force, dial;
    private TextView detail;
    private boolean visible, immersive, widePresentationOpened;
    private FoldLayout fold = FoldLayout.COMPACT;
    private double filtered, lateral, longitudinal, top, peak;
    private long performanceStart;

    SpeedDashboard(MainActivity activity, DrivingHome home, SharedPreferences settings) {
        this.activity = activity;
        this.home = home;
        this.settings = settings;
        sensors = activity.getSystemService(SensorManager.class);
    }

    View view() {
        if (root != null) return root;
        root = home.column();
        boolean landscape = landscapeDeck();
        deck = landscape ? home.row() : home.column();
        deck.setGravity(Gravity.CENTER);
        root.addView(deck, new LinearLayout.LayoutParams(-1, 0, 1));

        actionCard = card(tr("目前動作", "Current action"));
        action = home.label("—", 24, true);
        action.setGravity(Gravity.CENTER);
        actionCard.addView(action, new LinearLayout.LayoutParams(-1, 0, 1));
        actionCard.setOnClickListener(v -> immersive(!immersive));

        speedCard = card(tr("時速", "Speed"));
        source = home.label("GPS", 13, true);
        source.setGravity(Gravity.END);
        speedCard.addView(source);
        display = new FrameLayout(activity);
        speedCard.addView(display, new LinearLayout.LayoutParams(-1, 0, 1));
        LinearLayout speedText = home.column();
        speedText.setGravity(Gravity.CENTER);
        digits = home.label("—", landscape ? 65 : 74, true);
        digits.setTypeface(Typeface.create("sans-serif-black", Typeface.NORMAL));
        digits.setFontFeatureSettings("tnum");
        digits.setGravity(Gravity.CENTER);
        digits.setMaxLines(1);
        unit = home.label("km/h", 16, false);
        unit.setGravity(Gravity.CENTER);
        speedText.addView(digits);
        speedText.addView(unit);
        display.addView(speedText, new FrameLayout.LayoutParams(-1, -1));
        dial = new Gauge(true);
        dial.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        dial.setVisibility(View.GONE);
        display.addView(dial, new FrameLayout.LayoutParams(-1, -1));
        display.setOnClickListener(v -> immersive(!immersive));
        display.setOnLongClickListener(v -> { options(); return true; });

        forceCard = card("G-Force");
        force = new Gauge(false);
        force.setContentDescription("G-Force");
        forceCard.addView(force, new LinearLayout.LayoutParams(-1, 0, 1));
        forceCard.setOnClickListener(v -> immersive(!immersive));
        addCard(actionCard, landscape, .85f, false);
        addCard(speedCard, landscape, 1.2f, true);
        addCard(forceCard, landscape, 1f, true);

        tools = home.row();
        tools.setPadding(0, home.dp(8), 0, 0);
        Button computer = home.control(tr("電腦遙測", "Computer telemetry"), this::toggleComputer);
        computer.setOnLongClickListener(v -> { connection(); return true; });
        tools.addView(computer);
        tools.addView(home.control(tr("儀表設定", "Instruments"), this::options));
        tools.addView(home.control(tr("遊戲遙測", "Game telemetry"), this::details));
        root.addView(tools);
        tracking = home.control("", home::toggleTracking);
        tracking.setGravity(Gravity.CENTER);
        root.addView(tracking);
        render();
        openWidePresentation();
        return root;
    }

    private LinearLayout card(String title) {
        LinearLayout card = home.column();
        card.setPadding(home.dp(13), home.dp(10), home.dp(13), home.dp(10));
        card.setBackground(Ui.round(home.dp(24), home.surface()));
        card.addView(home.label(title, 14, true));
        return card;
    }

    private void addCard(View card, boolean landscape, float weight, boolean gap) {
        deck.addView(card, cardSize(landscape, weight, gap));
    }

    private LinearLayout.LayoutParams cardSize(boolean landscape, float weight, boolean gap) {
        var size = landscape ? new LinearLayout.LayoutParams(0, -1, weight) : new LinearLayout.LayoutParams(-1, 0, weight);
        if (gap) {
            if (landscape) size.leftMargin = home.dp(8);
            else size.topMargin = home.dp(8);
        }
        return size;
    }

    void adapt(FoldLayout layout) {
        if (fold.equals(layout)) return;
        fold = layout;
        if (deck == null) return;
        boolean wide = landscapeDeck();
        deck.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        actionCard.setLayoutParams(cardSize(wide, .85f, false));
        speedCard.setLayoutParams(cardSize(wide, 1.2f, true));
        forceCard.setLayoutParams(cardSize(wide, 1, true));
        digits.setTextSize(wide ? 65 : 74);
        openWidePresentation();
    }

    private boolean landscapeDeck() {
        return fold.tabletop() || (!fold.book() && activity.getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE);
    }

    void active(boolean active) {
        if (visible == active) return;
        visible = active;
        if (active) {
            Sensor sensor = sensors == null ? null : sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION);
            if (sensor != null) sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI);
            if (settings.getBoolean("acEnabled", false)) connectSaved();
            ui.post(frame);
            openWidePresentation();
        } else {
            ui.removeCallbacks(frame);
            if (sensors != null) sensors.unregisterListener(this);
            telemetry.close();
            detail = null;
            lateral = longitudinal = 0;
        }
    }

    private void openWidePresentation() {
        if (widePresentationOpened || !visible || !fold.wide() || root == null) return;
        widePresentationOpened = true;
        ui.post(() -> { if (visible && fold.wide()) immersive(true); });
    }

    boolean exitImmersive() {
        if (!immersive) return false;
        immersive(false);
        return true;
    }

    private void immersive(boolean hide) {
        if (root == null) return;
        immersive = hide;
        actionCard.setVisibility(hide ? View.GONE : View.VISIBLE);
        forceCard.setVisibility(hide ? View.GONE : View.VISIBLE);
        tools.setVisibility(hide ? View.GONE : View.VISIBLE);
        tracking.setVisibility(hide ? View.GONE : View.VISIBLE);
        speedCard.getChildAt(0).setVisibility(hide ? View.GONE : View.VISIBLE);
        source.setVisibility(hide ? View.GONE : View.VISIBLE);
        speedCard.setBackground(hide ? null : Ui.round(home.dp(24), home.surface()));
        activity.speedImmersive(hide);
        render();
    }

    private void toggleComputer() {
        if (settings.getString("acHost", "").isBlank()) connection();
        else if (settings.getBoolean("acEnabled", false)) {
            settings.edit().putBoolean("acEnabled", false).apply();
            telemetry.close();
            render();
        } else {
            settings.edit().putBoolean("acEnabled", true).apply();
            connectSaved();
        }
    }

    private void connectSaved() {
        String host = settings.getString("acHost", "");
        if (!host.isBlank() && visible) telemetry.connect(host);
    }

    void connection() {
        EditText host = home.input(tr("電腦 IP 或主機名", "Computer IP or hostname"), settings.getString("acHost", ""), 253);
        home.dialog().setTitle(tr("速度來源", "Speed source")).setView(host)
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setNeutralButton(tr("使用 GPS", "Use GPS"), (d, w) -> {
                settings.edit().putBoolean("acEnabled", false).apply();
                telemetry.close();
                render();
            }).setPositiveButton(tr("連接 Assetto Corsa", "Connect Assetto Corsa"), (d, w) -> {
                String value = host.getText().toString().strip();
                if (value.isEmpty() || !value.matches("[a-zA-Z0-9.:_-]+")) {
                    home.toast(tr("請輸入有效嘅電腦地址", "Enter a valid computer address"));
                    return;
                }
                settings.edit().putString("acHost", value).putBoolean("acEnabled", true).apply();
                connectSaved();
            }).show();
    }

    private void details() {
        TextView label = home.label("", 16, false);
        label.setPadding(home.dp(22), home.dp(10), home.dp(22), home.dp(8));
        label.setFontFeatureSettings("tnum");
        AlertDialog panel = home.dialog().setTitle(tr("遊戲遙測", "Game telemetry")).setView(label)
            .setNegativeButton(tr("關閉", "Close"), null)
            .setNeutralButton(tr("速度來源", "Speed source"), (d, w) -> connection()).create();
        detail = label;
        panel.setOnDismissListener(d -> detail = null);
        panel.show();
        render();
    }

    void options() {
        home.dialog().setTitle(tr("儀表設定", "Instruments"))
            .setItems(new String[]{tr("時速單位", "Speed unit"), tr("全屏儀表", "Full-screen instruments"),
                tr("速度來源", "Speed source"), tr("性能場次", "Performance sessions"),
                tr("數字顯示效果", "Speed display effects")}, (d, which) -> {
                    if (which == 0) units();
                    if (which == 1) { activity.showSpeedScreen(); immersive(true); }
                    if (which == 2) connection();
                    if (which == 3) performance();
                    if (which == 4) displayOptions();
                }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    private void units() {
        home.dialog().setTitle(tr("時速單位", "Speed unit")).setSingleChoiceItems(new String[]{"km/h", "mph"},
            settings.getBoolean("mph", false) ? 1 : 0, (d, which) -> {
                settings.edit().putBoolean("mph", which == 1).apply();
                d.dismiss();
                render();
            }).show();
    }

    private void displayOptions() {
        home.dialog().setTitle(tr("數字顯示效果", "Speed display effects"))
            .setMultiChoiceItems(new String[]{tr("隱藏時速數字", "Hide speed digits"), tr("時速平滑", "Smooth speed"),
                tr("視差", "Parallax"), "F Mode"},
                new boolean[]{settings.getBoolean("hideSpeed", false), settings.getBoolean("smoothSpeed", true),
                    settings.getBoolean("parallax", true), settings.getBoolean("fMode", false)}, (d, which, enabled) -> {
                        String[] keys = {"hideSpeed", "smoothSpeed", "parallax", "fMode"};
                        settings.edit().putBoolean(keys[which], enabled).apply();
                        render();
                    }).setPositiveButton(tr("完成", "Done"), null).show();
    }

    void performance() {
        String[] actions = {performanceStart > 0 ? tr("結束場次", "Finish session") : tr("開始場次", "Start session"),
            tr("場次記錄", "Session history")};
        home.dialog().setTitle(tr("性能場次", "Performance sessions")).setItems(actions, (d, which) -> {
            if (which == 1) performanceHistory();
            else if (performanceStart == 0) {
                performanceStart = SystemClock.elapsedRealtime();
                top = peak = 0;
                home.toast(tr("場次錄製中", "Recording performance"));
            } else finishPerformance();
        }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    private void finishPerformance() {
        long elapsed = SystemClock.elapsedRealtime() - performanceStart;
        performanceStart = 0;
        String summary = home.date(System.currentTimeMillis()) + "\n" + DrivingHome.durationMillis(elapsed)
            + " · " + Math.round(top) + " km/h · " + String.format(Locale.ROOT, "%.2f G", peak);
        try {
            JSONArray old = new JSONArray(settings.getString("performance", "[]"));
            JSONArray updated = new JSONArray().put(summary);
            for (int i = 0; i < Math.min(49, old.length()); i++) updated.put(old.getString(i));
            settings.edit().putString("performance", updated.toString()).apply();
        } catch (org.json.JSONException ignored) {}
        home.dialog().setTitle(tr("場次已完成", "Session finished")).setMessage(summary)
            .setPositiveButton(tr("關閉", "Close"), null).show();
    }

    private void performanceHistory() {
        try {
            JSONArray saved = new JSONArray(settings.getString("performance", "[]"));
            String[] rows = new String[saved.length()];
            for (int i = 0; i < rows.length; i++) rows[i] = saved.getString(i);
            AlertDialog.Builder dialog = home.dialog().setTitle(tr("場次記錄", "Session history"));
            if (rows.length == 0) dialog.setMessage(tr("暫時未有場次", "No sessions yet"));
            else dialog.setItems(rows, null);
            dialog.setPositiveButton(tr("關閉", "Close"), null).show();
        } catch (org.json.JSONException ignored) {}
    }

    private void render() {
        if (root == null) return;
        AcTelemetry.Reading game = telemetry.reading();
        boolean useGame = settings.getBoolean("acEnabled", false);
        double gps = home.speed();
        double speed = game == null ? useGame ? -1 : gps : game.sample().speed();
        double gx = game != null ? game.sample().lateral() : lateral;
        double gy = game != null ? game.sample().longitudinal() : longitudinal;
        if (!Double.isFinite(gx)) gx = 0;
        if (!Double.isFinite(gy)) gy = 0;
        if (performanceStart != 0 && visible) {
            top = Math.max(top, speed);
            peak = Math.max(peak, Math.hypot(gx, gy));
        }
        if (game == null || speed < 0 || !settings.getBoolean("smoothSpeed", true) || filtered < 0) filtered = speed;
        else {
            double diff = speed - filtered;
            filtered += Math.abs(diff) < .65 ? diff : diff * .31;
        }
        boolean mph = settings.getBoolean("mph", false), hide = settings.getBoolean("hideSpeed", false);
        String symbol = mph ? "mph" : "km/h";
        double value = filtered * (mph ? .621371 : 1);
        String speedText = speed < 0 ? "—" : Long.toString(Math.round(value));
        boolean useDial = immersive && settings.getBoolean("fMode", false);
        set(digits, hide ? "" : speedText);
        set(unit, hide ? "" : symbol);
        digits.setVisibility(useDial ? View.INVISIBLE : View.VISIBLE);
        unit.setVisibility(useDial ? View.INVISIBLE : View.VISIBLE);
        dial.setVisibility(useDial ? View.VISIBLE : View.GONE);
        if (useDial) dial.update(value, mph ? 150 : 240, 0, 0, speedText + " " + symbol,
            game == null ? "" : game.sample().gearName());
        boolean parallax = settings.getBoolean("parallax", true) && !useDial;
        digits.setTranslationX(parallax ? (float) (gx * home.dp(12)) : 0);
        digits.setTranslationY(parallax ? (float) (-gy * home.dp(8)) : 0);
        digits.setScaleX(immersive && !useDial ? 1.22f : 1);
        digits.setScaleY(immersive && !useDial ? 1.22f : 1);
        set(source, game != null ? "Assetto Corsa" : useGame
            ? telemetry.state().equals("error") ? tr("連線失敗", "Connection failed") : tr("等待 AC 遙測", "Waiting for AC")
            : speed < 0 ? tr("等候 GPS", "GPS waiting") : "GPS");
        String driveAction = speed < 0 ? "—" : speed < 2 ? tr("已停定", "Stopped")
            : gy < -.17 ? tr("煞車", "Braking") : gy > .17 ? tr("加速", "Accelerating")
            : Math.abs(gx) > .19 ? (gx < 0 ? tr("左轉", "Left turn") : tr("右轉", "Right turn"))
            : tr("行駛", "Driving");
        set(action, driveAction);
        force.update(0, 1, gx, gy, String.format(Locale.ROOT, "%.2f G", Math.hypot(gx, gy)), "");
        set(tracking, DrivingService.running() ? tr("停止背景駕駛狀態", "Stop background driving status")
            : tr("開始背景駕駛狀態", "Start background driving status"));
        if (detail != null) set(detail, game == null ? tr("等待遊戲數據", "Waiting for game data") : gameDetails(game));
    }

    private String gameDetails(AcTelemetry.Reading reading) {
        AcTelemetry.Sample sample = reading.sample();
        return reading.names().car() + "\n" + reading.names().track() + " " + reading.names().configuration()
            + "\n\n" + sample.gearName() + "  ·  " + Math.round(sample.rpm()) + " RPM"
            + "\n" + tr("圈數 ", "Lap ") + sample.lap()
            + "\n" + tr("目前 ", "Current ") + AcTelemetry.lapTime(sample.current())
            + "\n" + tr("上一圈 ", "Last ") + AcTelemetry.lapTime(sample.last())
            + "\n" + tr("最快 ", "Best ") + AcTelemetry.lapTime(sample.best())
            + "\n\n" + tr("油門 ", "Throttle ") + Math.round(sample.throttle() * 100) + "%"
            + "  ·  " + tr("煞車 ", "Brake ") + Math.round(sample.brake() * 100) + "%";
    }

    private static void set(TextView view, String value) {
        if (!android.text.TextUtils.equals(view.getText(), value)) view.setText(value);
    }

    @Override public void onSensorChanged(SensorEvent event) {
        double x = event.values[0] / SensorManager.GRAVITY_EARTH;
        double y = event.values[1] / SensorManager.GRAVITY_EARTH;
        int rotation = activity.getDisplay() == null ? Surface.ROTATION_0 : activity.getDisplay().getRotation();
        double gx = switch (rotation) {
            case Surface.ROTATION_90 -> -y;
            case Surface.ROTATION_180 -> -x;
            case Surface.ROTATION_270 -> y;
            default -> x;
        };
        double gy = switch (rotation) {
            case Surface.ROTATION_90 -> x;
            case Surface.ROTATION_180 -> -y;
            case Surface.ROTATION_270 -> -x;
            default -> y;
        };
        lateral += .26 * (Math.max(-4, Math.min(4, gx)) - lateral);
        longitudinal += .26 * (Math.max(-4, Math.min(4, gy)) - longitudinal);
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}
    @Override public void close() { active(false); }
    private String tr(String zh, String en) { return home.tr(zh, en); }

    private final class Gauge extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF arc = new RectF();
        private final boolean analog;
        private double value, limit, x, y;
        private String text = "", gear = "";

        Gauge(boolean analog) { super(activity); this.analog = analog; }

        void update(double value, double limit, double x, double y, String text, String gear) {
            if (Math.abs(this.value - value) < .05 && this.limit == limit && Math.abs(this.x - x) < .003
                    && Math.abs(this.y - y) < .003 && this.text.equals(text) && this.gear.equals(gear)) return;
            this.value = value;
            this.limit = limit;
            this.x = x;
            this.y = y;
            this.text = text;
            this.gear = gear;
            invalidate();
        }

        @Override protected void onDraw(Canvas canvas) {
            float cx = getWidth() / 2f, cy = getHeight() / 2f;
            float r = Math.min(cx, cy) * (analog ? .86f : .82f);
            if (r < 6) return;
            paint.setStrokeWidth(home.dp(1));
            paint.setStyle(Paint.Style.STROKE);
            paint.setColor(home.dark() ? 0xff8090a8 : 0xffb5c2d2);
            if (analog) {
                arc.set(cx - r, cy - r, cx + r, cy + r);
                paint.setColor(0xffe29449);
                paint.setStrokeWidth(home.dp(2));
                canvas.drawArc(arc, 140, 260, false, paint);
                for (int i = 0; i <= 24; i++) {
                    double angle = Math.toRadians(140 + i * 260 / 24.0);
                    float a = r * (i % 4 == 0 ? .85f : .93f);
                    canvas.drawLine(cx + a * (float) Math.cos(angle), cy + a * (float) Math.sin(angle),
                        cx + r * (float) Math.cos(angle), cy + r * (float) Math.sin(angle), paint);
                }
                double angle = Math.toRadians(140 + Math.max(0, Math.min(1, value / Math.max(1, limit))) * 260);
                paint.setStrokeWidth(home.dp(4));
                paint.setColor(0xfff2633c);
                canvas.drawLine(cx, cy, cx + r * .81f * (float) Math.cos(angle), cy + r * .81f * (float) Math.sin(angle), paint);
            } else {
                canvas.drawCircle(cx, cy, r, paint);
                canvas.drawCircle(cx, cy, r / 2, paint);
                canvas.drawLine(cx - r, cy, cx + r, cy, paint);
                canvas.drawLine(cx, cy - r, cx, cy + r, paint);
                paint.setColor(Ui.ACCENT);
                paint.setStyle(Paint.Style.FILL);
                double cap = Math.max(1, Math.hypot(x, y));
                canvas.drawCircle(cx + (float) (x / cap) * r, cy - (float) (y / cap) * r, home.dp(5), paint);
            }
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(home.dark() ? 0xfff3f5ff : Ui.INK);
            paint.setTextAlign(Paint.Align.CENTER);
            paint.setTypeface(Typeface.DEFAULT_BOLD);
            paint.setTextSize(Math.max(home.dp(11), Math.min(home.dp(26), r / (analog ? 4 : 5))));
            canvas.drawText(text, cx, cy + r * .69f, paint);
            if (analog && !gear.isEmpty()) canvas.drawText(gear, cx, cy + r * .29f, paint);
        }
    }
}
