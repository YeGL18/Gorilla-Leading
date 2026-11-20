package com.gorilla.leading;

import android.widget.TextView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;

import java.util.List;
import java.util.Locale;
import java.util.function.Supplier;

final class DrivingRoutes {
    private final DrivingHome home;
    private final JourneyStore store;
    private final Supplier<StreetMap> map;
    private RoutePlanner.Route selected;
    private JourneyStore.Place destination;
    private JourneyStore.Place via;
    private boolean visitedVia;
    private JourneyStore.Prediction proposed;
    private TextView status;
    private int generation;
    private int step;

    DrivingRoutes(DrivingHome home, JourneyStore store, Supplier<StreetMap> map) {
        this.home = home;
        this.store = store;
        this.map = map;
    }

    void statusView(TextView status) { this.status = status; }
    boolean active() { return selected != null; }

    void choose(ParkingMemory.Point point, String label) {
        JourneyStore.Place place = new JourneyStore.Place("", point, label);
        home.dialog().setTitle(label)
            .setItems(new String[]{tr("最佳路線", "Best route"), tr("喺其他地圖開啟", "Open in another map"),
                tr("儲存為目的地", "Save as destination")}, (d, which) -> {
                if (which == 0) calculate(place);
                if (which == 1) home.externalNavigate(point, label);
                if (which == 2) save(place);
            }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    void destinations() {
        store.async(store::places, places -> {
            if (!home.attached()) return;
            if (places.isEmpty()) {
                home.dialog().setTitle(tr("目的地", "Destinations"))
                    .setMessage(tr("長按地圖選點，再儲存為目的地。", "Touch and hold the map, then save the point as a destination."))
                    .setPositiveButton(tr("關閉", "Close"), null).show();
                return;
            }
            home.dialog().setTitle(tr("目的地", "Destinations"))
                .setItems(places.stream().map(JourneyStore.Place::name).toArray(String[]::new), (d, which) -> {
                    JourneyStore.Place place = places.get(which);
                    home.dialog().setTitle(place.name())
                        .setItems(new String[]{tr("最佳路線", "Best route"), tr("喺地圖顯示", "Show on map"),
                            tr("編輯名稱", "Edit name"), tr("刪除目的地", "Delete destination")}, (sheet, action) -> {
                            if (action == 0) calculate(place);
                            if (action == 1) home.focusPoint(place.point(), place.name());
                            if (action == 2) save(place);
                            if (action == 3) remove(place);
                        }).show();
                }).setNegativeButton(tr("關閉", "Close"), null).show();
        }, this::failed);
    }

    void predict(ParkingMemory.Point point) { predict(point, false); }

    void predict(ParkingMemory.Point point, boolean automatic) {
        store.async(() -> store.predict(point, System.currentTimeMillis()), prediction -> {
            if (!home.attached() || (automatic && !home.mapVisible())) return;
            if (prediction == null) {
                if (!automatic) home.toast(tr("未有足夠到訪同出發記錄。", "There is not enough driving history for a prediction."));
                return;
            }
            if (automatic && prediction.count() >= 3 && prediction.confidence() >= .85) {
                proposed = prediction;
                home.predictionBanner(tr("預測目的地", "Predicted destination") + " · " + named(prediction.place()).name(),
                    () -> predictionCard(prediction));
            } else predictionCard(prediction);
        }, this::failed);
    }

    private void predictionCard(JourneyStore.Prediction prediction) {
        JourneyStore.Place first = named(prediction.place());
        JourneyStore.Place second = prediction.after() == null ? null : named(prediction.after());
        int pad = home.dp(24);
        LinearLayout card = home.column();
        card.setPadding(pad, pad, pad, pad);
        card.setBackground(Ui.round(home.dp(30), 0xff202b39));
        ScrollView scroll = new ScrollView(card.getContext());
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(card);
        var sheet = home.dialog().setView(scroll).create();
        predictionLabel(card, tr("路線預測", "Route prediction"), 23, true, 0xffffffff, 0);
        predictionLabel(card, tr("根據過往習慣判斷", "Based on past trips"), 14, false, 0xffbac6d4, 5);
        predictionLabel(card, first.name(), 20, true, 0xffffffff, 18);
        if (second != null) {
            predictionLabel(card, tr("之後再去", "Then") + " · " + second.name() + " · "
                + Math.round(prediction.afterConfidence() * 100) + "%", 14, false, 0xffd1dbe6, 5);
        }
        int confidence = (int) Math.round(prediction.confidence() * 100);
        String info = String.format(Locale.ROOT, tr("信心 %d%% · 樣本 %d", "%d%% confidence · %d trips"), confidence, prediction.count());
        predictionLabel(card, info, 13, false, 0xffd1dbe6, 17);
        ProgressBar progress = new ProgressBar(card.getContext(), null, android.R.attr.progressBarStyleHorizontal);
        progress.setMax(100);
        progress.setProgress(confidence);
        progress.setProgressTintList(android.content.res.ColorStateList.valueOf(0xff5cb9ff));
        progress.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        card.addView(progress, new LinearLayout.LayoutParams(-1, home.dp(12)));
        predictionAction(card, tr("前往下一站", "Route to next stop"), true, () -> {
            sheet.dismiss();
            proposed = null;
            calculate(first);
        });
        if (second != null) predictionAction(card, tr("兩站路線", "Route both stops"), false, () -> {
            sheet.dismiss();
            proposed = null;
            calculate(second, first);
        });
        predictionAction(card, tr("略過", "Skip"), false, () -> {
            sheet.dismiss();
            proposed = null;
        });
        sheet.show();
        if (sheet.getWindow() != null) sheet.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
    }

    private JourneyStore.Place named(JourneyStore.Place place) {
        return place.name().isBlank() ? new JourneyStore.Place(place.id(), place.point(), home.addressFor(place.point())) : place;
    }

    private void predictionLabel(LinearLayout card, String text, int size, boolean bold, int color, int top) {
        TextView label = home.label(text, size, bold);
        label.setTextColor(color);
        label.setPadding(0, home.dp(top), 0, 0);
        card.addView(label);
    }

    private void predictionAction(LinearLayout card, String text, boolean primary, Runnable action) {
        var button = home.control(text, action);
        button.setTextColor(primary ? 0xff17212d : 0xffeff6ff);
        button.setBackground(Ui.ripple(home.dp(24), primary ? 0xfff6f8fc : 0xff344355));
        var layout = new LinearLayout.LayoutParams(-1, -2);
        layout.topMargin = home.dp(primary ? 12 : 7);
        card.addView(button, layout);
    }

    private void save(JourneyStore.Place place) {
        var field = home.input(tr("目的地名稱", "Destination name"), place.name(), 200);
        home.dialog().setTitle(tr("儲存目的地", "Save destination")).setView(field)
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("儲存", "Save"), (d, which) -> {
                String name = field.getText().toString().trim();
                if (name.isEmpty()) return;
                store.async(() -> store.savePlace(place.point(), name), saved -> {
                    if (home.attached()) home.toast(tr("目的地已儲存", "Destination saved"));
                }, this::failed);
            }).show();
    }

    private void remove(JourneyStore.Place place) {
        home.dialog().setTitle(tr("刪除目的地？", "Delete destination?")).setMessage(place.name())
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("刪除", "Delete"), (d, which) -> store.async(() -> {
                store.deletePlace(place.id());
                return null;
            }, ignored -> destinations(), this::failed)).show();
    }

    private void calculate(JourneyStore.Place target) {
        calculate(target, null);
    }

    private void calculate(JourneyStore.Place target, JourneyStore.Place intermediate) {
        ParkingMemory.Point from = home.currentGps();
        if (from == null) {
            home.dialog().setTitle(tr("需要目前位置", "Current location needed"))
                .setMessage(tr("開啟定位後可以計算路線。", "Enable location to calculate a route."))
                .setNegativeButton(tr("關閉", "Close"), null)
                .setPositiveButton(tr("開啟定位", "Enable location"), (d, w) -> home.locate())
                .setNeutralButton(tr("喺其他地圖開啟", "Open in another map"), (d, w) -> home.externalNavigate(target.point(), target.name()))
                .show();
            return;
        }
        if (!store.options().getBoolean("routeConsent", false)) {
            home.dialog().setTitle(tr("計算路線", "Calculate route"))
                .setMessage(tr("FOSSGIS 路線服務會收到出發、途經站同目的地座標，以計算道路路線同預計時間。",
                    "The FOSSGIS routing service receives the start, any stops, and the destination to calculate a road route and estimate travel time."))
                .setNegativeButton(tr("取消", "Cancel"), null)
                .setPositiveButton(tr("繼續", "Continue"), (d, w) -> {
                    store.options().edit().putBoolean("routeConsent", true).apply();
                    calculate(target, intermediate);
                }).show();
            return;
        }
        int request = ++generation;
        if (status != null) status.setText(tr("計算路線…", "Calculating route…"));
        List<ParkingMemory.Point> stops = intermediate == null ? List.of(target.point()) : List.of(intermediate.point(), target.point());
        home.routeQuery(() -> RoutePlanner.calculate(from, stops), routes -> {
            if (request != generation || !home.attached()) return;
            if (routes.size() == 1) display(routes.get(0), target, intermediate);
            else home.dialog().setTitle(tr("選擇路線", "Choose a route"))
                .setItems(routes.stream().map(this::summary).toArray(String[]::new), (d, which) -> display(routes.get(which), target, intermediate))
                .setNegativeButton(tr("取消", "Cancel"), (d, w) -> update(from)).setOnCancelListener(d -> update(from)).show();
        }, () -> {
            if (request != generation || !home.attached()) return;
            update(from);
            home.dialog().setTitle(tr("路線暫時未能載入", "Route unavailable"))
                .setNegativeButton(tr("關閉", "Close"), null)
                .setPositiveButton(tr("喺其他地圖開啟", "Open in another map"), (d, w) -> home.externalNavigate(target.point(), target.name())).show();
        });
    }

    private void display(RoutePlanner.Route route, JourneyStore.Place target, JourneyStore.Place intermediate) {
        selected = route;
        destination = target;
        via = intermediate;
        visitedVia = false;
        step = 0;
        home.showRoute(target.point(), routeTitle());
        StreetMap view = map.get();
        view.lines(List.of(route.points()), null);
        view.routeStop(intermediate == null ? null : intermediate.point());
        view.fit(route.points());
        update(home.currentGps());
    }

    void update(ParkingMemory.Point position) {
        if (status == null) return;
        if (selected == null) {
            status.setText(tr("最佳路線", "Best route"));
            return;
        }
        if (!visitedVia && via != null && position != null && JourneyStore.meters(position, via.point()) <= 80) {
            visitedVia = true;
            map.get().routeStop(null);
        }
        List<RoutePlanner.Step> steps = selected.steps();
        if (position != null && step + 1 < steps.size() && JourneyStore.meters(position, steps.get(step + 1).point()) < 40) step++;
        String next = step < steps.size() ? instruction(steps.get(step)) : "";
        String text = summary(selected) + (next.isBlank() ? "" : " · " + next);
        if (!android.text.TextUtils.equals(status.getText(), text)) status.setText(text);
    }

    double destinationDistance(ParkingMemory.Point position) {
        JourneyStore.Place target = destination == null && proposed != null ? proposed.place() : destination;
        return target == null || position == null ? Double.NaN : JourneyStore.meters(position, target.point());
    }

    void open() {
        if (selected == null) {
            ParkingMemory.Point target = home.selectedTarget();
            if (target != null) calculate(new JourneyStore.Place("", target, home.addressFor(target)));
            else if (proposed != null) predictionCard(proposed);
            else destinations();
            return;
        }
        home.dialog().setTitle(routeTitle() + "\n" + summary(selected))
            .setItems(new String[]{tr("路線步驟", "Route steps"), tr("重新計算", "Recalculate"),
                tr("喺其他地圖開啟", "Open in another map"), tr("結束路線", "End route"),
                tr("報告地圖問題", "Report a map issue")}, (d, which) -> {
                if (which == 0) steps();
                if (which == 1) calculate(destination, visitedVia ? null : via);
                if (which == 2) {
                    JourneyStore.Place target = via == null || visitedVia ? destination : via;
                    home.externalNavigate(target.point(), target.name());
                }
                if (which == 3) clear();
                if (which == 4) home.openUri("https://www.openstreetmap.org/fixthemap");
            }).show();
    }

    private void steps() {
        home.dialog().setTitle(tr("路線步驟", "Route steps"))
            .setItems(selected.steps().stream().map(this::instruction).toArray(String[]::new), null)
            .setNeutralButton("FOSSGIS", (d, w) -> home.openUri(RoutePlanner.ATTRIBUTION))
            .setNegativeButton(tr("關閉", "Close"), null).show();
    }

    void clear() {
        generation++;
        selected = null;
        destination = null;
        via = null;
        if (map.get() != null) {
            map.get().lines(List.of(), null);
            map.get().routeStop(null);
        }
        update(null);
    }

    private String routeTitle() { return via == null ? destination.name() : via.name() + " → " + destination.name(); }

    private String summary(RoutePlanner.Route route) {
        return String.format(Locale.ROOT, "%.1f km · %d %s", route.meters() / 1000,
            Math.max(1, Math.round(route.seconds() / 60)), tr("分鐘", "min"));
    }

    private String instruction(RoutePlanner.Step step) {
        String action = switch (step.type()) {
            case "depart" -> tr("出發", "Depart");
            case "arrive" -> tr("到達", "Arrive");
            case "roundabout", "rotary" -> tr("迴旋處", "Roundabout");
            default -> switch (step.modifier()) {
                case "left", "slight left", "sharp left" -> tr("左轉", "Turn left");
                case "right", "slight right", "sharp right" -> tr("右轉", "Turn right");
                case "uturn" -> tr("掉頭", "Make a U-turn");
                default -> tr("直行", "Continue");
            };
        };
        return step.street().isBlank() ? action : action + " · " + step.street();
    }

    private String tr(String zh, String en) { return home.tr(zh, en); }
    private void failed() { if (home.attached()) home.toast(tr("未能讀取駕駛資料", "Driving data unavailable")); }
}
