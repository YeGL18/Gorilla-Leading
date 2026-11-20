package com.gorilla.leading;

import android.app.AlertDialog;
import android.app.Dialog;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.Window;
import android.widget.Button;
import android.widget.CalendarView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.function.ToDoubleFunction;

final class TripHistory implements AutoCloseable {
    private final MainActivity activity;
    private final DrivingHome home;
    private final JourneyStore store;
    private final Handler playbackClock = new Handler(Looper.getMainLooper());
    private final Runnable frame = this::playbackFrame;
    private Dialog replayDialog;
    private StreetMap replayMap;
    private Button play, rate;
    private SeekBar timeline;
    private ReplayChart speedChart, elevationChart;
    private TextView readout;
    private JourneyStore.Trip trip;
    private long position, lastFrame, lastReadout;
    private boolean playing, follow, userSeeking;
    private int multiplier = 1;

    TripHistory(MainActivity activity, DrivingHome home, JourneyStore store) {
        this.activity = activity;
        this.home = home;
        this.store = store;
    }

    void open() {
        home.dialog().setTitle(tr("行程及到訪", "Trips and visits"))
            .setItems(new String[]{tr("行程回看", "Trip replay"), tr("到訪記錄", "Visits"),
                tr("泊車記錄", "Parking history")}, (d, which) -> {
                    if (which == 0) library();
                    if (which == 1) visits();
                    if (which == 2) home.history();
                }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    void library() {
        AlertDialog.Builder builder = home.dialog();
        LinearLayout content = home.column();
        content.setPadding(home.dp(12), 0, home.dp(12), home.dp(4));
        CalendarView calendar = new CalendarView(builder.getContext());
        calendar.setMaxDate(System.currentTimeMillis());
        content.addView(calendar);
        LinearLayout trips = home.column();
        ScrollView list = new ScrollView(builder.getContext());
        list.addView(trips);
        content.addView(list, new LinearLayout.LayoutParams(-1, home.dp(188)));
        AlertDialog dialog = builder.setTitle(tr("行程回看", "Trip replay")).setView(content)
            .setNegativeButton(tr("關閉", "Close"), null)
            .setNeutralButton(tr("結束錄製", "Finish trip"), (d, w) -> {
                store.finish();
                library();
            }).create();
        calendar.setOnDateChangeListener((view, year, month, day) -> listDay(LocalDate.of(year, month + 1, day), trips, dialog));
        dialog.show();
        listDay(LocalDate.now(), trips, dialog);
    }

    private void listDay(LocalDate day, LinearLayout rows, AlertDialog dialog) {
        ZoneId zone = ZoneId.systemDefault();
        long start = day.atStartOfDay(zone).toInstant().toEpochMilli();
        long end = day.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli();
        rows.setTag(day);
        rows.removeAllViews();
        rows.addView(home.label(tr("載入…", "Loading…"), 15, false));
        store.async(() -> store.trips(start, end), values -> {
            if (!dialog.isShowing() || !day.equals(rows.getTag())) return;
            rows.removeAllViews();
            if (values.isEmpty()) rows.addView(home.label(tr("呢日未有行程", "No recorded trips"), 16, true));
            for (JourneyStore.Trip item : values) {
                String text = (item.origin().isBlank() ? tr("行車路線", "Driving route") : item.origin()) + "\n"
                    + home.date(item.first().time()) + " · " + stats(item);
                Button row = home.control(text, () -> {
                    dialog.dismiss();
                    replay(item);
                });
                row.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
                row.setMinHeight(home.dp(66));
                rows.addView(row);
            }
        }, this::failed);
    }

    void visits() {
        store.async(store::visits, values -> {
            if (!home.attached()) return;
            AlertDialog.Builder builder = home.dialog().setTitle(tr("到訪記錄", "Visits"));
            if (values.isEmpty()) builder.setMessage(tr("停留達設定時間後，記錄會喺呢度出現。", "Visits appear here after the configured dwell time."));
            else builder.setItems(values.stream().map(visit -> (visit.name().isBlank() ? home.addressFor(visit.point()) : visit.name())
                + "\n" + home.date(visit.arrival())).toArray(String[]::new), (d, which) -> visit(values.get(which)));
            builder.setNegativeButton(tr("關閉", "Close"), null).show();
        }, this::failed);
    }

    private void visit(JourneyStore.Visit visit) {
        String title = visit.name().isBlank() ? home.addressFor(visit.point()) : visit.name();
        String detail = tr("到達 ", "Arrived ") + home.date(visit.arrival()) + "\n"
            + (visit.departure() == 0 ? tr("未有離開時間", "Departure time unavailable")
                : tr("離開 ", "Departed ") + home.date(visit.departure())) + "\n"
            + (visit.driving() ? tr("開車到達", "Arrived by car") : tr("停留點", "Stay"));
        home.dialog().setTitle(title).setMessage(detail).setNegativeButton(tr("關閉", "Close"), null)
            .setPositiveButton(tr("喺地圖顯示", "Show on map"), (d, w) -> home.focusPoint(visit.point(), title)).show();
    }

    private void replay(JourneyStore.Trip item) {
        close();
        trip = item;
        position = 0;
        follow = false;
        multiplier = 1;
        Dialog dialog = new Dialog(activity, home.dark() ? android.R.style.Theme_Material_NoActionBar
            : android.R.style.Theme_Material_Light_NoActionBar);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        replayDialog = dialog;
        LinearLayout layout = home.column();
        layout.setBackgroundColor(home.dark() ? 0xff161e29 : 0xfff3f6f9);
        layout.setOnApplyWindowInsetsListener((view, insets) -> {
            var bars = insets.getInsets(android.view.WindowInsets.Type.systemBars() | android.view.WindowInsets.Type.displayCutout());
            int edge = home.dp(16);
            view.setPadding(edge + bars.left, home.dp(8) + bars.top, edge + bars.right, edge + bars.bottom);
            return insets;
        });
        LinearLayout top = home.row();
        TextView title = home.label(tr("行程回看", "Trip replay"), 24, true);
        top.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        top.addView(home.control(tr("關閉", "Close"), dialog::dismiss));
        layout.addView(top);
        TextView summary = home.label(home.date(item.first().time()) + "  ·  " + stats(item), 14, false);
        summary.setPadding(0, home.dp(6), 0, home.dp(8));
        layout.addView(summary);

        android.widget.FrameLayout frame = new android.widget.FrameLayout(activity);
        frame.setBackground(Ui.round(home.dp(22), home.surface()));
        frame.setClipToOutline(true);
        replayMap = new StreetMap(activity, ignored -> {}, ignored -> {});
        replayMap.appearance(home.dark());
        TextView attribution = home.control("© OpenStreetMap", () -> home.openUri("https://www.openstreetmap.org/copyright"));
        replayMap.mountBase(frame, () -> attribution.setVisibility(View.GONE));
        frame.addView(replayMap, new android.widget.FrameLayout.LayoutParams(-1, -1));
        attribution.setTextSize(10);
        var corner = new android.widget.FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.END);
        frame.addView(attribution, corner);
        layout.addView(frame, new LinearLayout.LayoutParams(-1, 0, 1));
        boolean landscape = activity.getResources().getConfiguration().orientation
            == android.content.res.Configuration.ORIENTATION_LANDSCAPE;
        boolean mph = store.options().getBoolean("mph", false);
        speedChart = new ReplayChart(item, tr("時速", "Speed") + " · " + (mph ? "mph" : "km/h"),
            JourneyStore.Fix::speed, 0xff41a4ff);
        elevationChart = new ReplayChart(item, tr("海拔", "Elevation") + " · m", JourneyStore.Fix::altitude, 0xff40a68e);
        if (landscape) {
            LinearLayout charts = home.row();
            charts.addView(speedChart, new LinearLayout.LayoutParams(0, home.dp(43), 1));
            charts.addView(elevationChart, new LinearLayout.LayoutParams(0, home.dp(43), 1));
            layout.addView(charts);
        } else {
            layout.addView(speedChart, new LinearLayout.LayoutParams(-1, home.dp(52)));
            layout.addView(elevationChart, new LinearLayout.LayoutParams(-1, home.dp(52)));
        }
        readout = home.label("", 16, true);
        readout.setGravity(Gravity.CENTER);
        readout.setPadding(0, home.dp(10), 0, 0);
        readout.setFontFeatureSettings("tnum");
        layout.addView(readout);
        timeline = new SeekBar(activity);
        timeline.setContentDescription(tr("行程時間軸", "Trip timeline"));
        timeline.setMax(10_000);
        timeline.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                if (fromUser) seek(Math.round(progress / 10000.0 * item.duration()));
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { userSeeking = true; }
            @Override public void onStopTrackingTouch(SeekBar bar) { userSeeking = false; lastFrame = 0; }
        });
        layout.addView(timeline);

        LinearLayout controls = home.row();
        controls.setGravity(Gravity.CENTER);
        play = home.control(tr("播放", "Play"), this::toggle);
        controls.addView(play);
        rate = home.control("1×", () -> {
            multiplier = multiplier == 1 ? 2 : multiplier == 2 ? 4 : multiplier == 4 ? 8 : 1;
            rate.setText(multiplier + "×");
        });
        controls.addView(rate);
        controls.addView(home.control(tr("跟隨", "Follow"), () -> {
            follow = !follow;
            seek(position);
        }));
        controls.addView(home.control(tr("刪除", "Delete"), () -> delete(item)));
        layout.addView(controls);
        dialog.setContentView(layout);
        dialog.setOnDismissListener(d -> {
            if (replayDialog == dialog) replayDialog = null;
            disposePlayback();
        });
        dialog.show();
        if (dialog.getWindow() != null) {
            androidx.core.view.WindowCompat.setDecorFitsSystemWindows(dialog.getWindow(), false);
            var controller = new androidx.core.view.WindowInsetsControllerCompat(dialog.getWindow(), layout);
            controller.setAppearanceLightStatusBars(!home.dark());
            controller.setAppearanceLightNavigationBars(!home.dark());
        }
        replayMap.active(true);
        List<ParkingMemory.Point> points = item.fixes().stream().map(JourneyStore.Fix::point).toList();
        replayMap.lines(paths(item), item.first().point());
        replayMap.fit(points);
        seek(0);
    }

    private static List<List<ParkingMemory.Point>> paths(JourneyStore.Trip trip) {
        ArrayList<List<ParkingMemory.Point>> paths = new ArrayList<>();
        List<ParkingMemory.Point> current = new ArrayList<>();
        JourneyStore.Fix last = null;
        int stride = Math.max(1, trip.fixes().size() / 1800);
        for (int i = 0; i < trip.fixes().size(); i++) {
            JourneyStore.Fix next = trip.fixes().get(i);
            boolean newPath = last == null || !last.connects(next);
            if (newPath) {
                if (last != null && current.size() > 0) current.add(last.point());
                if (current.size() > 1) paths.add(current);
                current = new ArrayList<>();
            }
            if (newPath || i % stride == 0 || i + 1 == trip.fixes().size()) current.add(next.point());
            last = next;
        }
        if (current.size() > 1) paths.add(current);
        return paths;
    }

    private void toggle() {
        if (trip == null) return;
        if (playing) {
            playing = false;
            play.setText(tr("播放", "Play"));
            playbackClock.removeCallbacks(frame);
            return;
        }
        if (position >= trip.duration()) seek(0);
        playing = true;
        lastFrame = 0;
        play.setText(tr("暫停", "Pause"));
        playbackClock.post(frame);
    }

    private void playbackFrame() {
        if (!playing || trip == null) return;
        long now = SystemClock.uptimeMillis();
        if (!userSeeking && lastFrame != 0) seek(position + Math.min(150, now - lastFrame) * multiplier);
        lastFrame = now;
        if (position >= trip.duration()) {
            toggle();
            return;
        }
        playbackClock.postDelayed(frame, 40);
    }

    private void seek(long value) {
        if (trip == null) return;
        position = Math.max(0, Math.min(trip.duration(), value));
        JourneyStore.Fix fix = trip.at(trip.first().time() + position);
        replayMap.playhead(fix.point(), follow);
        long now = SystemClock.uptimeMillis();
        if (playing && !userSeeking && now - lastReadout < 100 && position < trip.duration()) return;
        lastReadout = now;
        if (!userSeeking) timeline.setProgress((int) (10000.0 * position / Math.max(1, trip.duration())));
        speedChart.invalidate();
        elevationChart.invalidate();
        String elevation = Double.isFinite(fix.altitude()) ? Math.round(fix.altitude()) + " m" : "— m";
        readout.setText(DrivingHome.durationMillis(position) + " / " + DrivingHome.durationMillis(trip.duration())
            + "    " + speedLabel(fix.speed()) + "    " + elevation);
    }

    private String stats(JourneyStore.Trip trip) {
        return DrivingHome.durationMillis(trip.duration()) + " · " + String.format(Locale.ROOT, "%.1f km", trip.distance() / 1000)
            + (Double.isFinite(trip.topSpeed()) ? " · " + speedLabel(trip.topSpeed()) : "");
    }

    private String speedLabel(double speed) {
        boolean mph = store.options().getBoolean("mph", false);
        return (Double.isFinite(speed) ? Long.toString(Math.round(speed * (mph ? .621371 : 1))) : "—")
            + (mph ? " mph" : " km/h");
    }

    private void delete(JourneyStore.Trip item) {
        home.dialog().setTitle(tr("刪除呢段行程？", "Delete this trip?"))
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("刪除", "Delete"), (d, w) -> store.async(() -> {
                store.deleteTrip(item.id());
                return null;
            }, ignored -> {
                close();
                if (home.attached()) library();
            }, this::failed)).show();
    }

    private void disposePlayback() {
        playbackClock.removeCallbacks(frame);
        playing = false;
        if (replayMap != null) replayMap.close();
        replayMap = null;
        speedChart = null;
        elevationChart = null;
        trip = null;
    }

    @Override public void close() {
        if (replayDialog != null) replayDialog.dismiss();
        else disposePlayback();
    }

    void hostVisible(boolean visible) { if (replayMap != null) replayMap.active(visible); }

    void lowMemory() { if (replayMap != null) replayMap.lowMemory(); }

    private void failed() { if (home.attached()) home.toast(tr("未能讀取行程資料", "Trip history unavailable")); }
    private String tr(String zh, String en) { return home.tr(zh, en); }

    private final class ReplayChart extends View {
        private final JourneyStore.Trip recorded;
        private final String label;
        private final ToDoubleFunction<JourneyStore.Fix> metric;
        private final int accent;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path path = new Path();

        ReplayChart(JourneyStore.Trip recorded, String label,
                    ToDoubleFunction<JourneyStore.Fix> metric, int accent) {
            super(activity);
            this.recorded = recorded;
            this.label = label;
            this.metric = metric;
            this.accent = accent;
            setContentDescription(label);
        }

        @Override protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
            path.reset();
            var values = recorded.fixes().stream().mapToDouble(metric).filter(Double::isFinite).summaryStatistics();
            if (values.getCount() == 0) return;
            double span = Math.max(1, values.getMax() - values.getMin());
            JourneyStore.Fix previous = null;
            boolean continuous = false;
            int stride = Math.max(1, recorded.fixes().size() / 900);
            for (int i = 0; i < recorded.fixes().size(); i++) {
                JourneyStore.Fix fix = recorded.fixes().get(i);
                double value = metric.applyAsDouble(fix);
                if (previous == null || !previous.connects(fix)) continuous = false;
                previous = fix;
                if (!Double.isFinite(value)) {
                    continuous = false;
                    continue;
                }
                if (continuous && i % stride != 0 && i + 1 != recorded.fixes().size()) continue;
                float x = chartX(fix.time() - recorded.first().time());
                float y = height - home.dp(5) - (float) ((value - values.getMin()) / span * (height - home.dp(26)));
                if (continuous) path.lineTo(x, y);
                else path.moveTo(x, y);
                continuous = true;
            }
        }

        @Override protected void onDraw(Canvas canvas) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(home.dark() ? 0xffe0e5ee : 0xff45546b);
            paint.setTextSize(home.dp(11));
            canvas.drawText(label, home.dp(7), home.dp(14), paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(home.dp(2));
            paint.setColor(accent);
            canvas.drawPath(path, paint);
            paint.setColor(home.dark() ? 0xffcbd5e1 : 0xff3d4c63);
            paint.setStrokeWidth(home.dp(1));
            float x = chartX(position);
            canvas.drawLine(x, home.dp(19), x, getHeight() - home.dp(3), paint);
        }

        private float chartX(long elapsed) {
            return home.dp(7) + (float) (elapsed / (double) Math.max(1, recorded.duration())) * (getWidth() - home.dp(14));
        }

        @Override public boolean onTouchEvent(MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                    if (playing) toggle();
                    double fraction = (event.getX() - home.dp(7)) / Math.max(1, getWidth() - home.dp(14));
                    seek(Math.round(fraction * recorded.duration()));
                    if (event.getActionMasked() == MotionEvent.ACTION_UP) performClick();
                    return true;
                }
                default -> { return super.onTouchEvent(event); }
            }
        }

        @Override public boolean performClick() {
            super.performClick();
            return true;
        }
    }
}
