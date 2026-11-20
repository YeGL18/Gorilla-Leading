package com.gorilla.leading;

import android.app.AlertDialog;
import android.os.Handler;
import android.os.Looper;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.View;
import android.widget.ArrayAdapter;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;

import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;
import java.util.function.Function;

final class MapLayers implements AutoCloseable {
    private enum Layer { NONE, AIRPORT, LPG, CAMERAS, METERS, LANDMARKS }

    private final MainActivity activity;
    private final DrivingHome home;
    private final StreetMap map;
    private final TextView caption;
    private final MeterFeed meters = new MeterFeed();
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Runnable refreshMeters = () -> loadMeters(false);

    private Layer layer = Layer.NONE;
    private MeterFeed.Vehicle vehicle = MeterFeed.Vehicle.ALL;
    private MapCatalog.Airport airport;
    private List<MapCatalog.Site> current = List.of();
    private boolean visible;
    private boolean meterLoading;
    private int selection;

    MapLayers(MainActivity activity, DrivingHome home, StreetMap map, TextView caption) {
        this.activity = activity;
        this.home = home;
        this.map = map;
        this.caption = caption;
    }

    void menu() {
        String[] choices = {title(Layer.AIRPORT), title(Layer.LPG), title(Layer.CAMERAS),
            title(Layer.METERS), title(Layer.LANDMARKS), tr("關閉圖層", "Hide layers")};
        home.dialog().setTitle(tr("地圖圖層", "Map layers")).setItems(choices, (dialog, which) -> {
            switch (which) {
                case 0 -> load(Layer.AIRPORT);
                case 1 -> load(Layer.LPG);
                case 2 -> load(Layer.CAMERAS);
                case 3 -> meterOptions();
                case 4 -> load(Layer.LANDMARKS);
                case 5 -> {
                    select(Layer.NONE);
                    display(List.of());
                }
            }
        }).setNegativeButton(tr("取消", "Cancel"), null).show();
    }

    private void select(Layer next) {
        selection++;
        layer = next;
        meterLoading = false;
        ui.removeCallbacks(refreshMeters);
        caption.setText(title(next));
        caption.setVisibility(next == Layer.NONE ? View.GONE : View.VISIBLE);
    }

    private void load(Layer next) {
        select(next);
        display(List.of());
        int requested = selection;
        caption.setText(tr("載入圖層…", "Loading layer…"));
        worker.execute(() -> {
            try {
                if (next == Layer.AIRPORT) {
                    MapCatalog.Airport catalog = MapCatalog.airport(activity, home.english());
                    ui.post(() -> {
                        if (!valid(requested)) return;
                        airport = catalog;
                        display(catalog.sites());
                        map.center(new ParkingMemory.Point(22.315, 113.934), 15.8);
                        if (visible) airportSearch();
                    });
                } else {
                    List<MapCatalog.Site> sites = switch (next) {
                        case LPG -> MapCatalog.lpg(activity, home.english());
                        case LANDMARKS -> MapCatalog.landmarks(activity, home.english());
                        default -> MapCatalog.cameras(activity, home.english());
                    };
                    ui.post(() -> {
                        if (!valid(requested)) return;
                        display(sites);
                        if (visible) browseSites();
                    });
                }
            } catch (Exception error) {
                ui.post(() -> failed(requested));
            }
        });
    }

    private void display(List<MapCatalog.Site> sites) {
        current = sites;
        caption.setText(title(layer));
        map.sites(sites, this::details);
    }

    void openCurrent() {
        switch (layer) {
            case AIRPORT -> { if (airport != null) airportSearch(); else menu(); }
            case LPG, CAMERAS, LANDMARKS -> browseSites();
            case METERS -> home.dialog().setTitle(title(layer))
                .setItems(new String[]{tr("搜尋目前地圖範圍", "Search this area"),
                    tr("查看最近咪錶", "Browse nearby meters"), tr("更改車型", "Change vehicle type")},
                    (dialog, which) -> {
                        if (which == 0) loadMeters(true);
                        if (which == 1) browseSites();
                        if (which == 2) meterOptions();
                    }).show();
            case NONE -> menu();
        }
    }

    void meterOptions() {
        MeterFeed.Vehicle[] vehicles = MeterFeed.Vehicle.values();
        home.dialog().setTitle(tr("咪錶車型", "Meter vehicle type"))
            .setItems(Arrays.stream(vehicles).map(type -> type.name(home.english())).toArray(String[]::new), (dialog, which) -> {
                vehicle = vehicles[which];
                select(Layer.METERS);
                display(List.of());
                loadMeters(true);
            }).setNegativeButton(tr("取消", "Cancel"), null).show();
    }

    private void loadMeters(boolean showList) {
        if (layer != Layer.METERS || !visible || meterLoading) return;
        int requested = selection;
        MeterFeed.Vehicle type = vehicle;
        ParkingMemory.Point center = map.centerPoint();
        meterLoading = true;
        if (current.isEmpty() || showList) caption.setText(tr("載入咪錶…", "Loading meters…"));
        worker.execute(() -> {
            try {
                List<MapCatalog.Site> sites = meters.nearby(center, type, home.english());
                ui.post(() -> {
                    if (!valid(requested)) return;
                    meterLoading = false;
                    display(sites);
                    if (visible && showList) browseSites();
                    queueRefresh();
                });
            } catch (Exception error) {
                ui.post(() -> {
                    if (!valid(requested)) return;
                    meterLoading = false;
                    failed(requested);
                    queueRefresh();
                });
            }
        });
    }

    void visibility(boolean visible) {
        boolean changed = this.visible != visible;
        this.visible = visible;
        if (!changed) return;
        if (visible && layer == Layer.METERS) loadMeters(false);
        queueRefresh();
    }

    private void queueRefresh() {
        ui.removeCallbacks(refreshMeters);
        if (visible && layer == Layer.METERS) ui.postDelayed(refreshMeters, 60_000);
    }

    private boolean valid(int request) { return request == selection && !activity.isDestroyed() && !activity.isFinishing(); }

    private void failed(int request) {
        if (!valid(request)) return;
        caption.setText(tr("圖層載入失敗", "Layer unavailable"));
        if (visible) home.toast(tr("圖層暫未能載入，請稍後重試。", "This layer could not load. Try again later."));
    }

    private void airportSearch() {
        AirportSearch search = new AirportSearch();
        picker(tr("搜尋航空公司", "Find an airline"), airport.airlines(),
            airline -> airline.label(home.english()), MapCatalog.Airline::searchable, search::show);
    }

    private final class AirportSearch {
        void show(MapCatalog.Airline airline) {
            String aisles = String.join(", ", airline.aisles());
            String label = airline.terminal() + " · " + tr("登機手續行段 ", "Check-in aisles ") + aisles;
            List<MapCatalog.Site> matches = airport.sites().stream()
                .filter(site -> airline.zones().contains(Integer.parseInt(site.glyph()))).toList();
            String zones = airline.zones().isEmpty() ? tr("資料未有建議落客區。", "No recommended zone in the catalog.")
                : tr("建議落客區 ", "Suggested zones ") + airline.zones().toString().replace("[", "").replace("]", "");
            AlertDialog.Builder dialog = home.dialog().setTitle(airline.label(home.english()))
                .setMessage(label + "\n" + zones + "\n" + tr("資料日期 ", "Catalog date ") + airport.updatedAt())
                .setNegativeButton(tr("關閉", "Close"), null)
                .setNeutralButton(tr("機場資料", "Airport information"), (d, w) -> home.openUri(MapCatalog.AIRPORT));
            if (!matches.isEmpty()) dialog.setPositiveButton(tr("喺地圖顯示", "Show on map"), (d, w) -> {
                display(matches);
                map.center(matches.get(0).point(), 16.8);
                home.showLayerPoint(matches.get(0));
                if (matches.size() == 1) details(matches.get(0));
                else picker(tr("選擇落客區", "Choose a drop-off zone"), matches, MapCatalog.Site::title,
                    MapCatalog.Site::title, MapLayers.this::details);
            });
            dialog.show();
        }
    }

    private void browseSites() {
        if (current.isEmpty()) {
            home.dialog().setTitle(title(layer))
                .setMessage(tr("目前地圖範圍未有資料。", "No data for this area."))
                .setPositiveButton(tr("關閉", "Close"), null).show();
            return;
        }
        picker(title(layer), current, MapCatalog.Site::title,
            site -> site.title() + " " + site.detail(), this::details);
    }

    private void details(MapCatalog.Site site) {
        home.showLayerPoint(site);
        map.center(site.point(), 17);
        AlertDialog.Builder dialog = home.dialog().setTitle(site.title()).setMessage(site.detail())
            .setNegativeButton(tr("關閉", "Close"), null)
            .setPositiveButton(tr("導航", "Directions"), (d, w) -> home.navigate(site.point(), site.title()));
        if (!site.source().isBlank()) dialog.setNeutralButton(tr("資料來源", "Source"), (d, w) -> home.openUri(site.source()));
        dialog.show();
    }

    private <T> void picker(String title, List<T> items, Function<T, String> label,
                            Function<T, String> searchable, Consumer<T> picked) {
        AlertDialog.Builder builder = home.dialog();
        LinearLayout content = new LinearLayout(builder.getContext());
        content.setOrientation(LinearLayout.VERTICAL);
        int padding = Ui.dp(activity, 16);
        content.setPadding(padding, 0, padding, 0);
        EditText search = new EditText(builder.getContext());
        search.setSingleLine(true);
        search.setHint(tr("搜尋", "Search"));
        content.addView(search);
        ListView list = new ListView(builder.getContext());
        int available = activity.getResources().getDisplayMetrics().heightPixels / 3;
        content.addView(list, new LinearLayout.LayoutParams(-1, Math.min(Ui.dp(activity, 330), available)));
        AlertDialog dialog = builder.setTitle(title).setView(content)
            .setNegativeButton(tr("關閉", "Close"), null).create();
        Consumer<String> filter = query -> {
            String normalized = query.trim().toLowerCase(Locale.ROOT);
            List<T> shown = items.stream().filter(item -> searchable.apply(item).toLowerCase(Locale.ROOT).contains(normalized)).toList();
            list.setAdapter(new ArrayAdapter<>(dialog.getContext(), android.R.layout.simple_list_item_1,
                shown.stream().map(label).toList()));
            list.setOnItemClickListener((parent, view, position, id) -> {
                dialog.dismiss();
                picked.accept(shown.get(position));
            });
        };
        search.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) { filter.accept(s.toString()); }
            @Override public void afterTextChanged(Editable s) {}
        });
        filter.accept("");
        dialog.getWindow().setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        dialog.show();
    }

    private String title(Layer layer) {
        return switch (layer) {
            case AIRPORT -> tr("機場落客區", "Airport drop-off");
            case LPG -> tr("加氣站", "LPG stations");
            case CAMERAS -> tr("交通相機", "Traffic cameras");
            case METERS -> tr("咪錶", "Parking meters");
            case LANDMARKS -> tr("香港的士地點", "Hong Kong taxi landmarks");
            case NONE -> "";
        };
    }

    private String tr(String chinese, String english) { return home.tr(chinese, english); }

    @Override public void close() {
        selection++;
        worker.shutdownNow();
        ui.removeCallbacksAndMessages(null);
    }
}
