package com.gorilla.leading;

import android.Manifest;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ImageDecoder;
import android.graphics.Typeface;
import android.location.Geocoder;
import android.location.Location;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.provider.Settings;
import android.text.InputFilter;
import android.text.TextUtils;
import android.util.Base64;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.File;

import androidx.core.content.FileProvider;
import java.text.DateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class DrivingHome implements AutoCloseable {
    private static final int REQUEST_BLUETOOTH = 32;
    private static final int REQUEST_LOCATION = 30;
    private static final int REQUEST_NOTIFICATIONS = 31;
    private static final int PICK_PHOTO = 40;
    private static final int CAPTURE_PHOTO = 41;
    private static final int EXPORT = 42;
    private static final int IMPORT = 43;
    private static final int EXPORT_IOS = 44;

    private final MainActivity activity;
    private final ParkingMemory memory;
    private final SwiftStrings strings;
    private final DrivingLocation watch;
    private final JourneyStore journeys;
    private final TripHistory tripHistory;
    private final SpeedDashboard dashboard;
    private final PhoneHeading phoneHeading;
    private final DriveEffects effects;
    private final DrivingRoutes routes;
    private final ExecutorService network = Executors.newSingleThreadExecutor();
    private final ExecutorService files = Executors.newSingleThreadExecutor();
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Runnable refreshClock = new Runnable() {
        @Override public void run() {
            refresh();
            if (visible) ui.postDelayed(this, 1000);
        }
    };

    private StreetMap map;
    private MapLayers layers;
    private MapCatalog.Site layerPoint;
    private LinearLayout home, homeStage, capsuleSummary, addressRow, mapArea, mapTools, mapZoomControls, memoryPane;
    private CapsuleSwipeLayout addressCapsule;
    private android.animation.ValueAnimator capsuleSettle;
    private boolean capsuleMoving;
    private int capsuleHeight;
    private View previewSpace, hingeSpace, lowerSpace, mapGrip;
    private FoldLayout fold = FoldLayout.COMPACT;
    private int foldLeading, foldTop;
    private boolean dockedTools;
    private TextView routeStatus, cameraStatus, predictionStatus, compass, credits;
    private Runnable openPrediction;
    private final Runnable hidePrediction = () -> { if (predictionStatus != null) predictionStatus.setVisibility(View.GONE); };
    private FrameLayout mapFrame;
    private int mapMode, headingMode;
    private boolean followPosition;
    private double currentHeading;
    private int previewHeight;
    private boolean landscape, memoryExpanded, hadTravel;
    private long predictedAt;
    private ParkingMemory.Entry displayedMemory;
    private ParkingMemory.Point departureAnchor;
    private TextView address, mapStatus, memoryButton, parkingLine, destinationDistance, capsuleSpeed;
    private GpsBadge gps;
    private boolean gpsMapDetails;
    private final Runnable returnToGpsStatus = () -> { gpsMapDetails = false; updateGpsBadge(); };
    private LinearLayout boundaryToolbar;
    private TextView boundaryHint;
    private Button boundaryUndo, boundaryAdd, boundarySave;
    private ParkingArea editingArea;
    private List<ParkingMemory.Point> boundaryDraft = List.of();
    private final java.util.ArrayDeque<List<ParkingMemory.Point>> boundaryUndoHistory = new java.util.ArrayDeque<>();
    private boolean expandedBeforeBoundary, mapExpandedBeforeBoundary;
    private boolean visible, onMap, expanded = true, follow = true, largeMap;
    private boolean enableAfterLocation, enableAfterNotifications, notificationForParking;
    private String photoEntry, captureName;
    private final GpsSpeedFilter gpsSpeed = new GpsSpeedFilter();
    private Location latest;
    private double displaySpeed;
    private ParkingMemory.Point selected, resolvedPoint, resolvingPoint;
    private String selectedAreaId;
    private String resolvedAddress;
    private long nextLookup;
    private ParkingMemory.Point restoredMapCenter;
    private double restoredMapZoom;

    DrivingHome(MainActivity activity, Bundle state) {
        this.activity = activity;
        memory = ParkingMemory.shared(activity);
        strings = new SwiftStrings(activity, memory.snapshot().language());
        watch = new DrivingLocation(activity, this::updateLocation);
        journeys = JourneyStore.get(activity);
        tripHistory = new TripHistory(activity, this, journeys);
        routes = new DrivingRoutes(this, journeys, () -> map);
        dashboard = new SpeedDashboard(activity, this, journeys.options());
        phoneHeading = new PhoneHeading(activity, angle -> {
            if (headingMode == 2 && mapVisible()) applyHeading(angle);
        });
        effects = new DriveEffects(activity, journeys.options());
        headingMode = journeys.options().getInt("headingMode", 2);
        mapMode = journeys.options().getInt("mapMode", 1);
        if (mapMode == 2 && !StreetMap.satelliteAvailable()) mapMode = 1;
        if (DrivingBackup.pending(activity)) {
            journeys.async(() -> DrivingBackup.recover(activity, memory, journeys), recovered -> {
                if (recovered && attached()) activity.recreate();
            }, this::saveFailed);
        }
        if (state != null) {
            photoEntry = state.getString("parkingPhotoEntry");
            captureName = state.getString("parkingCaptureName");
            notificationForParking = state.getBoolean("notificationForParking");
            enableAfterLocation = state.getBoolean("enableAfterLocation");
            enableAfterNotifications = state.getBoolean("enableAfterNotifications");
            expanded = state.getBoolean("addressExpanded", true);
            largeMap = state.getBoolean("largeMap");
            if (state.containsKey("mapZoom")) {
                restoredMapCenter = new ParkingMemory.Point(state.getDouble("mapLatitude"), state.getDouble("mapLongitude"));
                restoredMapZoom = state.getDouble("mapZoom");
                follow = false;
            }
        }
    }

    void saveInstanceState(Bundle state) {
        state.putString("parkingPhotoEntry", photoEntry);
        state.putString("parkingCaptureName", captureName);
        state.putBoolean("notificationForParking", notificationForParking);
        state.putBoolean("enableAfterLocation", enableAfterLocation);
        state.putBoolean("enableAfterNotifications", enableAfterNotifications);
        state.putBoolean("addressExpanded", expanded);
        state.putBoolean("largeMap", largeMap);
        if (map != null) {
            var center = map.centerPoint();
            state.putDouble("mapLatitude", center.latitude());
            state.putDouble("mapLongitude", center.longitude());
            state.putDouble("mapZoom", map.zoomLevel());
        }
    }

    boolean english() { return !strings.chinese(); }
    String local(String value) { return strings.translate(value, value); }

    String colorGroup() { return journeys.options().getString("colorGroup", "classic"); }
    DrivingPalette palette() { return DrivingPalette.pick(colorGroup(), dark(), journeys.options().getInt("orbPreset", 0)); }

    boolean dark() {
        if (List.of("dark", "concept", "f").contains(colorGroup())) return true;
        if (colorGroup().equals("time")) {
            int hour = java.time.LocalTime.now().getHour();
            return hour < 6 || hour >= 19;
        }
        String theme = memory.snapshot().theme();
        return theme.equals("dark") || (theme.equals("system")
            && (activity.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES);
    }

    String tr(String chinese, String english) { return strings.translate(chinese, english); }

    View homeView(Runnable community) {
        if (home != null) return home;
        home = column();
        home.setPadding(0, 0, 0, dp(8));
        LinearLayout heading = row();
        heading.setPadding(0, 0, 0, dp(10));
        ImageView logo = new ImageView(activity);
        logo.setImageResource(R.drawable.gorilla_mark);
        logo.setColorFilter(ink());
        heading.addView(logo, new LinearLayout.LayoutParams(dp(26), dp(26)));
        TextView title = label("Gorilla", 29, true);
        title.setPadding(dp(9), 0, 0, 0);
        heading.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        ImageButton history = icon(R.drawable.ic_history, tr("行程及到訪", "Trips and visits"), tripHistory::open);
        LinearLayout.LayoutParams historyParams = new LinearLayout.LayoutParams(dp(44), dp(44));
        historyParams.topMargin = dp(8);
        heading.addView(history, historyParams);
        gps = new GpsBadge(activity);
        gps.setBackground(Ui.rippleStroke(dp(22), dark() ? 0xc43c4856 : 0xe8f7fbfd, dp(1), 0x36ffffff));
        gps.setClipToOutline(true);
        gps.setTextColor(muted());
        gps.setOnClickListener(v -> gpsAction());
        gps.setOnLongClickListener(v -> { locate(); return true; });
        Ui.pressFeedback(gps);
        gps.setMaxWidth(dp(154));
        LinearLayout.LayoutParams gpsParams = new LinearLayout.LayoutParams(-2, dp(44));
        gpsParams.setMarginStart(dp(8));
        heading.addView(gps, gpsParams);
        home.addView(heading);
        cameraStatus = control("", this::openTrafficWarning);
        cameraStatus.setVisibility(View.GONE);
        home.addView(cameraStatus);
        predictionStatus = control("", "", () -> {
            hidePrediction.run();
            if (openPrediction != null) openPrediction.run();
        });
        predictionStatus.setVisibility(View.GONE);
        home.addView(predictionStatus);

        landscape = activity.getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
        previewHeight = dp(207);
        homeStage = column();
        home.addView(homeStage, new LinearLayout.LayoutParams(-1, 0, 1));
        previewSpace = new View(activity);
        homeStage.addView(previewSpace);
        mapArea = row();
        mapArea.setGravity(Gravity.BOTTOM);
        LinearLayout tools = column();
        mapTools = tools;
        tools.addView(icon(R.drawable.ic_scan, tr("泊車互助", "Parking community"), community));
        ImageButton headingButton = icon(R.drawable.ic_locate, tr("地圖方向", "Map heading"), this::cycleHeading);
        headingButton.setOnLongClickListener(v -> { locate(); return true; });
        tools.addView(headingButton);
        tools.addView(icon(R.drawable.ic_search, tr("搜尋地圖", "Search map"), this::searchMap));
        tools.addView(icon(R.drawable.ic_layers, tr("地圖模式", "Map mode"), this::cycleMapMode));
        LinearLayout.LayoutParams toolsParams = new LinearLayout.LayoutParams(dp(48), -2);
        toolsParams.rightMargin = dp(8);
        mapArea.addView(tools, toolsParams);

        FrameLayout frame = new FrameLayout(activity);
        mapFrame = frame;
        frame.setBackground(Ui.round(dp(26), surface()));
        frame.setClipToOutline(true);
        map = new StreetMap(activity, this::select, hasTiles -> {
            if (mapStatus != null) mapStatus.setVisibility(hasTiles ? View.GONE : View.VISIBLE);
        });
        map.mountBase(frame, this::refreshMapAttribution);
        if (restoredMapCenter != null) map.center(restoredMapCenter, restoredMapZoom);
        map.imageryLabels(switch (strings.locale().getLanguage()) {
            case "yue" -> "tc";
            case "zh" -> strings.locale().getScript().equals("Hans") || strings.locale().getCountry().equals("CN") ? "sc" : "tc";
            default -> "en";
        });
        map.appearance(dark());
        map.onInteraction(() -> {
            followPosition = false;
            follow = false;
        });
        map.onBlankTap(() -> {
            if (!largeMap && !landscape) animateMapExpanded(true);
            else if (expanded && !routes.active()) toggleAddress();
        });
        map.setContentDescription(tr("地圖。長按選擇位置", "Map. Touch and hold to select a point."));
        frame.addView(map, new FrameLayout.LayoutParams(-1, -1));
        TextView layerCaption = control("", () -> layers.openCurrent());
        layerCaption.setTextSize(12);
        layerCaption.setSingleLine(true);
        layerCaption.setMaxWidth(dp(165));
        layerCaption.setVisibility(View.GONE);
        FrameLayout.LayoutParams layerParams = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.START);
        layerParams.setMargins(dp(6), dp(6), dp(6), dp(6));
        frame.addView(layerCaption, layerParams);
        layers = new MapLayers(activity, this, map, layerCaption);
        mapStatus = label(tr("載入地圖底圖…", "Loading map tiles…"), 12, true);
        mapStatus.setTextColor(muted());
        FrameLayout.LayoutParams placeholder = new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER);
        frame.addView(mapStatus, placeholder);
        ui.postDelayed(() -> {
            if (mapStatus != null) mapStatus.setText(tr("底圖未能載入 · 可長按選點", "Map tiles unavailable · hold to drop a pin"));
        }, 9000);
        LinearLayout zoom = column();
        mapZoomControls = zoom;
        compass = control("N", tr("地圖指南針", "Map compass"), this::cycleHeading);
        compass.setTextSize(13);
        zoom.addView(compass, new LinearLayout.LayoutParams(dp(46), dp(46)));
        zoom.addView(control("+", tr("放大地圖", "Zoom in"), () -> map.zoomBy(1)), new LinearLayout.LayoutParams(dp(46), dp(46)));
        zoom.addView(control("−", tr("縮小地圖", "Zoom out"), () -> map.zoomBy(-1)), new LinearLayout.LayoutParams(dp(46), dp(46)));
        FrameLayout.LayoutParams zoomParams = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.END);
        zoomParams.setMargins(dp(6), dp(6), dp(6), dp(6));
        frame.addView(zoom, zoomParams);
        TextView attribution = control("© OpenStreetMap", "", this::mapCredits);
        this.credits = attribution;
        attribution.setTextSize(10);
        attribution.setMinHeight(dp(32));
        FrameLayout.LayoutParams credits = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.END);
        credits.setMargins(0, 0, dp(8), dp(4));
        frame.addView(attribution, credits);
        credits.rightMargin = dp(60);
        ImageButton grip = icon(R.drawable.ic_expand, tr("調整地圖大小", "Resize map"), () -> animateMapExpanded(!largeMap));
        mapGrip = grip;
        FrameLayout.LayoutParams gripPosition = new FrameLayout.LayoutParams(dp(46), dp(46), Gravity.BOTTOM | Gravity.END);
        gripPosition.setMargins(0, 0, dp(6), dp(6));
        frame.addView(grip, gripPosition);
        resizeMapWith(grip);
        mapArea.addView(frame, new LinearLayout.LayoutParams(0, -1, 1));
        homeStage.addView(mapArea);
        hingeSpace = new View(activity);
        homeStage.addView(hingeSpace);
        lowerSpace = new View(activity);
        homeStage.addView(lowerSpace);

        CapsuleSwipeLayout capsule = new CapsuleSwipeLayout(activity, this::canSwipeAddress, height -> {
            if (addressRow == null) return;
            addressRow.setTranslationY(height == 0 ? 0 : height - addressCapsule.getPaddingBottom() - addressRow.getBottom());
        }, new CapsuleSwipeLayout.Swipe() {
            @Override public void move(float distance) { dragAddress(distance); }
            @Override public void finish(float distance, float projected) { finishAddressSwipe(distance, projected); }
        });
        addressCapsule = capsule;
        capsule.setGravity(Gravity.BOTTOM);
        capsule.setPadding(dp(16), dp(5), dp(16), dp(6));
        capsule.setBackground(Ui.round(dp(34), dark() ? 0xe91c333e : 0xe9edf5f7));
        LinearLayout.LayoutParams capsuleParams = new LinearLayout.LayoutParams(-1, -2);
        capsuleParams.topMargin = dp(16);
        capsuleParams.gravity = Gravity.CENTER_HORIZONTAL;
        homeStage.addView(capsule, capsuleParams);

        capsuleSummary = row();
        capsuleSummary.setGravity(Gravity.TOP);
        capsuleSummary.setPadding(0, dp(8), 0, 0);
        LinearLayout metrics = column();
        destinationDistance = label("", 14, false);
        destinationDistance.setMaxLines(2);
        metrics.addView(destinationDistance);
        parkingLine = label("", 17, true);
        parkingLine.setPadding(0, dp(12), 0, 0);
        parkingLine.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        metrics.addView(parkingLine);
        capsuleSummary.addView(metrics, new LinearLayout.LayoutParams(0, -2, 1));
        LinearLayout quickActions = column();
        memoryButton = control("", "", this::parkingMemory);
        memoryButton.setTextSize(14);
        memoryButton.setBackground(Ui.ripple(dp(26), dark() ? 0xff244953 : 0xffd8e8ec));
        quickActions.addView(memoryButton, new LinearLayout.LayoutParams(-1, -2));
        Button bestRoute = control(tr("最佳路線", "Best route"), routes::open);
        bestRoute.setTextSize(14);
        bestRoute.setBackground(Ui.ripple(dp(26), dark() ? 0xff414524 : 0xffeaeacf));
        LinearLayout.LayoutParams routeButtonParams = new LinearLayout.LayoutParams(-1, -2);
        routeButtonParams.topMargin = dp(7);
        quickActions.addView(bestRoute, routeButtonParams);
        LinearLayout.LayoutParams actionsParams = new LinearLayout.LayoutParams(dp(127), -2);
        actionsParams.leftMargin = dp(8);
        capsuleSummary.addView(quickActions, actionsParams);
        capsule.addView(capsuleSummary);

        addressRow = row();
        capsuleSpeed = label("", 13, true);
        capsuleSpeed.setTextColor(muted());
        capsuleSpeed.setPadding(0, 0, dp(9), 0);
        addressRow.addView(capsuleSpeed);
        address = label("", 15, true);
        address.setMinHeight(dp(44));
        address.setGravity(Gravity.CENTER_VERTICAL);
        address.setMaxLines(2);
        address.setEllipsize(TextUtils.TruncateAt.END);
        address.setOnClickListener(v -> toggleAddress());
        address.setOnLongClickListener(v -> {
            dialog().setTitle(currentPoint() == null ? tr("目前位置", "Current location") : addressFor(currentPoint()))
                .setItems(new String[]{tr("複製座標", "Copy coordinates"), tr("導航", "Directions")}, (d, which) -> {
                    if (which == 0) copyPoint();
                    else navigateCurrent();
                }).show();
            return true;
        });
        addressRow.addView(address, new LinearLayout.LayoutParams(0, -2, 1));
        capsule.addView(addressRow);
        routeStatus = control("", "", routes::open);
        routeStatus.setTextSize(13);
        capsule.addView(routeStatus);
        memoryPane = column();
        memoryPane.setVisibility(View.GONE);
        capsule.addView(memoryPane);
        boundaryToolbar = column();
        boundaryToolbar.setVisibility(View.GONE);
        LinearLayout boundaryControls = row();
        Button boundaryCancel = control(tr("取消", "Cancel"), this::endBoundaryDraw);
        boundaryUndo = control(tr("復原", "Undo"), () -> {
            if (!boundaryUndoHistory.isEmpty()) updateBoundary(boundaryUndoHistory.removeLast());
        });
        boundaryAdd = control(tr("加點", "Add point"), () -> changeVertex(boundaryDraft.size(), map.centerPoint(), true));
        boundarySave = control(tr("完成", "Done"), this::saveBoundary);
        for (Button button : List.of(boundaryCancel, boundaryUndo, boundaryAdd, boundarySave)) {
            button.setTextSize(13);
            button.setPadding(dp(2), 0, dp(2), 0);
            boundaryControls.addView(button, new LinearLayout.LayoutParams(0, -2, 1));
        }
        boundaryToolbar.addView(boundaryControls);
        boundaryHint = label("", 12, false);
        boundaryHint.setGravity(Gravity.CENTER);
        boundaryToolbar.addView(boundaryHint);
        capsule.addView(boundaryToolbar);
        routes.statusView(routeStatus);
        homeStage.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if ((fold.tabletop() && t != ot) || (fold.wide() && r - l != or - ol)) arrangeHome();
        });
        arrangeHome();
        applyMapMode();
        refresh();
        return home;
    }

    View speedView() { return dashboard.view(); }

    boolean exitSpeedImmersive() { return dashboard.exitImmersive(); }

    void setVisible(boolean nowVisible, boolean mapVisible) {
        boolean changed = visible != nowVisible || onMap != mapVisible;
        visible = nowVisible;
        onMap = mapVisible;
        if (map != null) map.active(nowVisible && mapVisible && mapMode != 0);
        if (layers != null) layers.visibility(nowVisible && mapVisible && mapMode != 0);
        phoneHeading.active(nowVisible && mapVisible && mapMode != 0 && headingMode == 2);
        if (!nowVisible) {
            effects.pause();
            if (capsuleMoving) {
                resetCapsuleMotion();
                refresh();
            }
        }
        dashboard.active(nowVisible && !mapVisible);
        if (!changed) return;
        watch.stop();
        ui.removeCallbacks(refreshClock);
        if (visible) {
            gpsSpeed.reset();
            startLocationWatch();
            refreshClock.run();
            if (memory.unreadable()) toast(tr("泊車記錄未能讀取，可由備份還原。", "Parking memory could not load. Restore it from a backup."));
        }
    }

    private void startLocationWatch() {
        boolean frequent = journeys.options().getBoolean("highFrequencyTracking", false);
        watch.start(!onMap || frequent ? 1000 : 2500);
    }

    void resume() {
        DrivingService.showParking(activity, memory.active(), english());
        if (visible) refresh();
    }

    void replayHostVisible(boolean visible) { tripHistory.hostVisible(visible); }

    void lowMemory() {
        if (map != null) map.lowMemory();
        tripHistory.lowMemory();
    }

    private void gpsAction() {
        if (!DrivingLocation.allowed(activity)) {
            locate();
            return;
        }
        if (!DrivingLocation.enabled(activity)) {
            activity.startActivity(new Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS));
            return;
        }
        if (gpsMapDetails) {
            ui.removeCallbacks(returnToGpsStatus);
            returnToGpsStatus.run();
            revealMap();
            layers.menu();
        } else {
            gpsMapDetails = true;
            updateGpsBadge();
            ui.postDelayed(returnToGpsStatus, 6500);
        }
    }

    private void updateGpsBadge() {
        if (gps == null) return;
        if (DrivingLocation.allowed(activity) && !DrivingLocation.enabled(activity)) {
            gps.show(tr("定位已關閉", "Location off"), dark() ? 0xffff8185 : 0xffbb3b45, false);
            return;
        }
        if (gpsMapDetails && DrivingLocation.allowed(activity)) {
            gps.show(tr("地圖詳情", "Map details"), 0, true);
            return;
        }
        int quality = !DrivingLocation.allowed(activity) ? 0
            : !DrivingLocation.fresh(latest, 30_000) ? (latest == null ? 1 : 4)
            : !DrivingLocation.precise(activity) ? 3
            : !latest.hasAccuracy() ? 1 : latest.getAccuracy() <= 10 ? 2 : latest.getAccuracy() <= 30 ? 3 : 4;
        String text = switch (quality) {
            case 0 -> tr("開啟定位", "Enable location");
            case 2 -> tr("GPS 就緒", "GPS Ready");
            case 3 -> tr("GPS 微弱", "GPS Weak");
            case 4 -> tr("GPS 丟失", "GPS Lost");
            default -> tr("GPS 等待中", "GPS Waiting");
        };
        int color = switch (quality) {
            case 2 -> dark() ? 0xff66dc9d : 0xff218648;
            case 3 -> dark() ? 0xffffcd61 : 0xffa66812;
            case 4 -> dark() ? 0xffff8185 : 0xffbb3b45;
            default -> muted();
        };
        gps.show(text, color, false);
    }

    void locate() {
        selected = null;
        selectedAreaId = null;
        layerPoint = null;
        follow = true;
        followPosition = true;
        revealMap();
        if (!DrivingLocation.allowed(activity)) {
            requestLocation(false);
        } else if (DrivingLocation.fresh(latest, 30_000)) {
            map.center(point(latest), 16);
        } else {
            locationUnavailable();
        }
        refresh();
    }

    private void requestLocation(boolean tracking) {
        enableAfterLocation = tracking;
        boolean asked = activity.getPreferences(0).getBoolean("drivingLocationRequested", false);
        if (asked && !activity.shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_COARSE_LOCATION)) {
            enableAfterLocation = false;
            dialog().setTitle(tr("定位權限", "Location permission"))
                .setMessage(tr("喺系統設定容許定位，或者長按地圖手動選點。", "Allow location in Settings or touch and hold on the map to pick a point."))
                .setNegativeButton(tr("取消", "Cancel"), null)
                .setPositiveButton(tr("系統設定", "Settings"), (d, w) -> activity.startActivity(
                    new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.getPackageName(), null))))
                .show();
            return;
        }
        activity.getPreferences(0).edit().putBoolean("drivingLocationRequested", true).apply();
        activity.requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION}, REQUEST_LOCATION);
    }

    private void locationUnavailable() {
        toast(tr("等候定位。亦可長按地圖選點。", "Waiting for location. Touch and hold the map to pick a point."));
    }

    void showLayerPoint(MapCatalog.Site site) {
        selectedAreaId = null;
        layerPoint = site;
        selected = site.point();
        follow = false;
        expanded = true;
        refresh();
    }

    private void select(ParkingMemory.Point point) {
        selectedAreaId = null;
        layerPoint = null;
        selected = point;
        if (point != null) {
            follow = false;
            expanded = true;
            resolve(point, true);
        }
        refresh();
    }

    private void updateLocation(Location location) {
        latest = location;
        if (location.hasSpeed()) {
            double raw = location.getSpeed() * 3.6;
            if (journeys.options().getBoolean("smoothSpeed", true)) {
                displaySpeed = gpsSpeed.update(raw, location.getElapsedRealtimeMillis());
            } else {
                gpsSpeed.reset();
                displaySpeed = raw;
            }
        }
        ParkingMemory.Point point = point(location);
        effects.fix(location);
        if (headingMode == 2) phoneHeading.reference(location);
        if (headingMode == 1 && mapVisible() && location.hasBearing() && location.hasSpeed() && location.getSpeed() >= 3) {
            applyHeading(location.getBearing());
        }
        if (!DrivingService.running()) {
            journeys.capture(location, addressFor(point));
            TrafficWarnings.get(activity).fix(location);
        }
        routes.update(point);
        predictDeparture(location, point);
        if (onMap && selected == null && map != null) {
            if (follow) {
                map.center(point, 16);
                follow = false;
            } else if (followPosition) map.followPoint(point, journeys.options().getBoolean("softMapTracking", false));
        }
        if (onMap && selected == null) resolve(point, false);
        refresh();
    }

    private void resolve(ParkingMemory.Point point, boolean immediate) {
        if (!Geocoder.isPresent() || (resolvedPoint != null && meters(resolvedPoint, point) < 45)
                || (resolvingPoint != null && meters(resolvingPoint, point) < 45)) return;
        long now = android.os.SystemClock.elapsedRealtime();
        if (!immediate && now < nextLookup) return;
        nextLookup = now + 25_000;
        resolvingPoint = point;
        try {
            new Geocoder(activity, strings.locale())
                .getFromLocation(point.latitude(), point.longitude(), 1, new Geocoder.GeocodeListener() {
                    @Override public void onGeocode(List<android.location.Address> results) {
                        String value = results.isEmpty() ? null : results.get(0).getAddressLine(0);
                        resolved(point, value);
                    }
                    @Override public void onError(String message) { resolved(point, null); }
                });
        } catch (RuntimeException e) {
            resolvingPoint = null;
        }
    }

    private void resolved(ParkingMemory.Point point, String address) {
        ui.post(() -> {
            if (activity.isDestroyed() || !point.equals(resolvingPoint)) return;
            resolvingPoint = null;
            resolvedPoint = point;
            resolvedAddress = address;
            refresh();
        });
    }

    private void refresh() {
        ParkingMemory.Entry entry = memory.active();
        ParkingMemory.Point current = currentPoint();
        boolean located = DrivingLocation.fresh(latest, 30_000);
        if (map != null && onMap) {
            map.markers(located ? point(latest) : null, entry == null ? null : entry.point(), selected);
            ParkingArea area = selectedParkingArea(entry);
            map.parkingBoundary(area == null ? List.of() : area.boundary());
        }
        if (cameraStatus != null) {
            TrafficWarnings.Warning warning = TrafficWarnings.get(activity).visible();
            cameraStatus.setVisibility(warning == null ? View.GONE : View.VISIBLE);
            if (warning != null) updateText(cameraStatus, TrafficWarnings.label(warning.camera(), english()) + " · " + warning.meters() + " m");
        }
        if (address != null) {
            if (editingArea != null) return;
            updateText(address, (expanded ? "⌄  " : "›  ") + (current == null
                ? tr("目前位置", "Current location") : addressFor(current)));
            boolean open = expanded || memoryExpanded || routes.active();
            if (!capsuleMoving) {
                ViewGroup.LayoutParams capsuleSize = addressCapsule.getLayoutParams();
                int width = capsuleWidth(open);
                if (!fold.adjacent() && capsuleSize.width != width) {
                    capsuleSize.width = width;
                    addressCapsule.setLayoutParams(capsuleSize);
                }
                addressCapsule.setMinimumHeight(open && !landscape ? dp(182) : 0);
                capsuleSummary.setVisibility(open && !memoryExpanded ? View.VISIBLE : View.GONE);
                capsuleSpeed.setVisibility(open && !memoryExpanded ? View.VISIBLE : View.GONE);
            }
            updateText(capsuleSpeed, speedText());
            double distance = routes.destinationDistance(currentGps());
            updateText(destinationDistance, tr("離目的地距離", "Distance to destination") + " · "
                + (Double.isFinite(distance) ? (distance < 1000 ? Math.round(distance) + " m"
                    : String.format(Locale.ROOT, "%.1f km", distance / 1000)) : "—"));
            String parked = entry == null ? "" : tr("已泊車 ", "Parked ") + duration(entry.parkedAt());
            routeStatus.setVisibility(!memoryExpanded && routes.active() ? View.VISIBLE : View.GONE);
            if (memoryExpanded) renderMemory(entry);
            updateText(parkingLine, entry != null ? parked : current != null && selected != null
                ? tr("已選地圖位置", "Map point selected") : speed() >= 12 ? tr("駕駛中", "Driving")
                    : located ? tr("停留中", "Stationary") : tr("等候定位", "Waiting for GPS"));
            updateText(memoryButton, entry == null ? tr("記低泊車", "Save parking") : tr("泊車記憶", "Parking memory"));
            updateGpsBadge();
        }
    }

    private static void updateText(TextView view, String text) {
        if (!TextUtils.equals(view.getText(), text)) view.setText(text);
    }

    boolean mapVisible() { return visible && onMap && map != null && mapMode != 0; }

    void predictionBanner(String text, Runnable open) {
        if (predictionStatus == null) return;
        openPrediction = open;
        updateText(predictionStatus, text);
        predictionStatus.setVisibility(View.VISIBLE);
        ui.removeCallbacks(hidePrediction);
        ui.postDelayed(hidePrediction, 3000);
    }

    private void predictDeparture(Location location, ParkingMemory.Point point) {
        if (!location.hasSpeed() || !location.hasAccuracy() || location.getAccuracy() > 50) return;
        if (location.getSpeed() < 1.5) {
            if (departureAnchor == null) departureAnchor = point;
            hadTravel = false;
            return;
        }
        if (location.getSpeed() < 4 || hadTravel) return;
        hadTravel = true;
        long now = android.os.SystemClock.elapsedRealtime();
        if (departureAnchor != null && !routes.active() && mapVisible() && now - predictedAt > 180_000
                && journeys.options().getBoolean("autoPrediction", true)) {
            predictedAt = now;
            routes.predict(departureAnchor, true);
        }
        departureAnchor = null;
    }

    private void renderMemory(ParkingMemory.Entry entry) {
        if (memoryPane == null) return;
        if (entry == null || !memoryExpanded) {
            memoryPane.setVisibility(View.GONE);
            if (entry == null) memoryExpanded = false;
            return;
        }
        memoryPane.setVisibility(View.VISIBLE);
        if (entry.equals(displayedMemory)) return;
        displayedMemory = entry;
        memoryPane.removeAllViews();
        LinearLayout line = row();
        TextView title = label(tr("泊車記憶", "Parking memory"), 17, true);
        line.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        line.addView(control(tr("關閉", "Close"), () -> {
            memoryExpanded = false;
            renderMemory(memory.active());
            refresh();
        }));
        memoryPane.addView(line);
        TextView place = label(entry.address() + (entry.floor().isBlank() ? "" : " · " + entry.floor())
            + (entry.bay().isBlank() ? "" : " · " + entry.bay()), 14, false);
        place.setMaxLines(2);
        memoryPane.addView(place);
        LinearLayout photos = row();
        photos.setPadding(0, dp(6), 0, dp(4));
        for (int i = 0; i < entry.photos().size(); i++) {
            int index = i;
            byte[] data = Base64.decode(entry.photos().get(i), Base64.NO_WRAP);
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inSampleSize = 4;
            ImageView thumb = new ImageView(activity);
            thumb.setBackground(Ui.round(dp(12), surface()));
            thumb.setClipToOutline(true);
            thumb.setScaleType(ImageView.ScaleType.CENTER_CROP);
            thumb.setImageBitmap(BitmapFactory.decodeByteArray(data, 0, data.length, options));
            thumb.setContentDescription(tr("查看相片 ", "View photo ") + (index + 1));
            thumb.setOnClickListener(v -> showPhoto(entry, index, null));
            var size = new LinearLayout.LayoutParams(dp(58), dp(46));
            size.rightMargin = dp(6);
            photos.addView(thumb, size);
        }
        if (entry.photos().size() < ParkingMemory.MAX_PHOTOS) photos.addView(control("+", tr("加入相片", "Add photo"), () -> choosePhoto(entry)));
        memoryPane.addView(photos);
        LinearLayout actions = row();
        actions.addView(control(tr("編輯", "Edit"), () -> edit(entry)));
        actions.addView(control(tr("尋車", "Find car"), () -> navigate(entry.point(), entry.address())));
        actions.addView(control(tr("分享", "Share"), () -> shareParking(entry)));
        actions.addView(control(tr("離場", "Depart"), () -> dialog().setTitle(tr("標記離場？", "Mark as departed?"))
            .setNegativeButton(tr("取消", "Cancel"), null).setPositiveButton(tr("離場", "Depart"), (d, w) -> {
                try {
                    memory.update(entry.leave(System.currentTimeMillis()));
                    updateParking();
                } catch (IOException e) { saveFailed(); }
            }).show()));
        memoryPane.addView(actions);
        ParkingArea area = memory.areaFor(entry.id());
        if (area != null) memoryPane.addView(control(tr("停車場範圍", "Parking area"), () -> areaActions(area)));
        if (activity.getResources().getConfiguration().fontScale > 1.25f) {
            // The full record form remains scrollable when controls require more space.
            actions.setVisibility(View.GONE);
            memoryPane.addView(control(tr("管理泊車記錄", "Manage parking record"), this::history));
        }
    }

    void focusPoint(ParkingMemory.Point point, String title) {
        activity.showDrivingMap();
        showRoute(point, title);
        map.center(point, 17);
    }

    void showRoute(ParkingMemory.Point point, String title) {
        activity.showDrivingMap();
        revealMap();
        layerPoint = new MapCatalog.Site(point, title, "", "", 0, "");
        selectedAreaId = null;
        selected = point;
        follow = false;
        expanded = true;
        refresh();
    }

    ParkingMemory.Point currentGps() {
        return DrivingLocation.fresh(latest, 30_000) ? point(latest) : null;
    }

    ParkingMemory.Point selectedTarget() { return selected; }
    boolean attached() { return !activity.isDestroyed() && !activity.isFinishing(); }

    <T> void routeQuery(JourneyStore.Query<T> query, java.util.function.Consumer<T> loaded, Runnable failed) {
        network.execute(() -> {
            try {
                T result = query.run();
                post(() -> loaded.accept(result));
            } catch (Exception error) { post(failed); }
        });
    }

    private void searchMap() {
        dialog().setTitle(tr("搜尋地圖", "Search map"))
            .setItems(new String[]{tr("搜尋地址", "Find address"), tr("目的地", "Destinations"),
                tr("預測目的地", "Predicted destination"), tr("地圖圖層", "Map layers")}, (d, which) -> {
                switch (which) {
                    case 0 -> findAddress();
                    case 1 -> routes.destinations();
                    case 2 -> {
                        ParkingMemory.Point current = currentGps();
                        if (current == null) locationUnavailable();
                        else routes.predict(current);
                    }
                    case 3 -> { revealMap(); layers.menu(); }
                }
            }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    private void findAddress() {
        EditText field = input(tr("輸入街道或地點", "Street or place"), "", 200);
        dialog().setTitle(tr("搜尋地址", "Find address")).setView(field)
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("搜尋", "Search"), (d, which) -> {
                String query = field.getText().toString().trim();
                if (query.isEmpty()) return;
                try {
                    new Geocoder(activity, strings.locale())
                        .getFromLocationName(query, 8, new Geocoder.GeocodeListener() {
                            @Override public void onGeocode(List<android.location.Address> matches) {
                                post(() -> showAddressMatches(matches));
                            }
                            @Override public void onError(String ignored) { post(() -> showAddressMatches(List.of())); }
                        });
                } catch (RuntimeException error) { showAddressMatches(List.of()); }
            }).show();
    }

    private void showAddressMatches(List<android.location.Address> matches) {
        List<android.location.Address> valid = matches.stream()
            .filter(a -> a.hasLatitude() && a.hasLongitude() && a.getAddressLine(0) != null).toList();
        if (valid.isEmpty()) {
            toast(tr("搵唔到地址", "No address found"));
            return;
        }
        dialog().setTitle(tr("搜尋結果", "Search results"))
            .setItems(valid.stream().map(a -> a.getAddressLine(0)).toArray(String[]::new), (d, which) -> {
                var address = valid.get(which);
                focusPoint(new ParkingMemory.Point(address.getLatitude(), address.getLongitude()), address.getAddressLine(0));
            }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    private void recordingPreferences() {
        var options = journeys.options();
        activity.openDrivingSettings(tr("到訪記錄設定", "Visit Recording"), list -> {
            list.group();
            list.toggle(tr("錄製行程", "Record trips"), options.getBoolean("recordTrips", true),
                checked -> setRecording("recordTrips", checked));
            list.toggle(tr("記錄到訪", "Record visits"), options.getBoolean("recordVisits", true),
                checked -> setRecording("recordVisits", checked));
            list.row(tr("保留期及停留時間", "Retention and dwell time"), this::recordingIntervals);
            list.group();
            list.row(tr("到訪記錄", "Visits"), tripHistory::visits);
            list.row(tr("行程回看", "Trip replay"), tripHistory::library);
        });
    }

    private void setRecording(String key, boolean enabled) {
        journeys.options().edit().putBoolean(key, enabled).apply();
        if (!enabled) journeys.finish();
    }

    private void recordingIntervals() {
        var options = journeys.options();
        LinearLayout fields = column();
        fields.setPadding(dp(20), 0, dp(20), 0);
        fields.addView(label(tr("行程保留日數", "Trip retention in days"), 14, true));
        EditText days = input("", Integer.toString(options.getInt("tripDays", 30)), 3);
        days.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
        fields.addView(days);
        fields.addView(label(tr("到訪最短停留分鐘", "Minimum dwell in minutes"), 14, true));
        EditText minutes = input("", Integer.toString(options.getInt("visitMinutes", 10)), 2);
        minutes.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
        fields.addView(minutes);
        dialog().setTitle(tr("記錄設定", "Recording settings")).setView(fields)
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("儲存", "Save"), (d, w) -> {
                try {
                    int retention = Integer.parseInt(days.getText().toString());
                    int dwell = Integer.parseInt(minutes.getText().toString());
                    options.edit().putInt("tripDays", Math.min(365, Math.max(1, retention)))
                        .putInt("visitMinutes", Math.min(60, Math.max(1, dwell))).apply();
                } catch (NumberFormatException error) {
                    toast(tr("請輸入有效時間", "Enter a valid duration"));
                }
            }).show();
    }

    private void setMapExpanded(boolean expand) {
        if (editingArea != null && !expand) return;
        largeMap = expand;
        arrangeHome();
    }

    private void animateMapExpanded(boolean expand) {
        if (largeMap != expand) animateHomeBounds();
        setMapExpanded(expand);
    }

    private void animateHomeBounds() {
        if (!homeStage.isLaidOut() || !android.animation.ValueAnimator.areAnimatorsEnabled()) return;
        var bounds = new android.transition.ChangeBounds();
        bounds.addTarget(mapArea).addTarget(addressCapsule);
        bounds.setDuration(260);
        bounds.setInterpolator(new android.view.animation.PathInterpolator(.2f, .72f, .26f, 1));
        android.transition.TransitionManager.beginDelayedTransition(homeStage, bounds);
    }

    private boolean canSwipeAddress() {
        return !memoryExpanded && editingArea == null && !routes.active() && capsuleSettle == null;
    }

    private boolean resizeAddressWithMotion() {
        return !landscape && !fold.wide() && android.animation.ValueAnimator.areAnimatorsEnabled();
    }

    private void dragAddress(float distance) {
        if (!resizeAddressWithMotion()) return;
        int compact = dp(55), open = dp(182);
        float height = expanded ? open - Math.max(0, distance) : compact + Math.max(0, -distance);
        sizeAddress(Math.max(compact, Math.min(open, Math.round(height))));
    }

    private void sizeAddress(int height) {
        capsuleMoving = true;
        capsuleHeight = height;
        addressCapsule.animatedHeight(height);
        float progress = (height - dp(55)) / (float) (dp(182) - dp(55));
        capsuleSummary.setVisibility(View.VISIBLE);
        capsuleSpeed.setVisibility(View.VISIBLE);
        capsuleSummary.setAlpha(progress);
        capsuleSpeed.setAlpha(progress);
        ViewGroup.LayoutParams layout = addressCapsule.getLayoutParams();
        int compact = Math.min(dp(270), homeStage.getWidth());
        layout.width = Math.round(compact + (homeStage.getWidth() - compact) * progress);
        layout.height = height;
        addressCapsule.setLayoutParams(layout);
    }

    private void finishAddressSwipe(float distance, float projected) {
        int direction = expanded ? 1 : -1;
        float travel = distance * direction, projectedTravel = projected * direction;
        boolean commit = (travel >= dp(50) && projectedTravel > dp(25))
            || (travel >= dp(20) && projectedTravel - travel > dp(75));
        if (commit) effects.haptic(address);
        boolean targetOpen = expanded != commit;
        if (!capsuleMoving) {
            expanded = targetOpen;
            refresh();
            return;
        }
        int targetHeight = dp(targetOpen ? 182 : 55);
        if (capsuleHeight == targetHeight) {
            expanded = targetOpen;
            resetCapsuleMotion();
            refresh();
            return;
        }
        capsuleSettle = android.animation.ValueAnimator.ofInt(capsuleHeight, targetHeight);
        capsuleSettle.setDuration(targetOpen ? 380 : 300);
        capsuleSettle.setInterpolator(new android.view.animation.PathInterpolator(.2f, .75f, .24f, 1));
        capsuleSettle.addUpdateListener(frame -> sizeAddress((int) frame.getAnimatedValue()));
        capsuleSettle.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animation) {
                if (capsuleSettle != animation) return;
                capsuleSettle = null;
                expanded = targetOpen;
                resetCapsuleMotion();
                refresh();
            }
        });
        capsuleSettle.start();
    }

    private void resetCapsuleMotion() {
        if (!capsuleMoving) return;
        if (capsuleSettle != null) {
            var settling = capsuleSettle;
            capsuleSettle = null;
            settling.cancel();
        }
        capsuleMoving = false;
        addressCapsule.animatedHeight(0);
        capsuleSummary.setAlpha(1);
        capsuleSpeed.setAlpha(1);
        addressRow.setTranslationY(0);
        ViewGroup.LayoutParams layout = addressCapsule.getLayoutParams();
        layout.height = -2;
        addressCapsule.setLayoutParams(layout);
    }

    void adapt(FoldLayout layout, boolean dockTools, int leading, int top) {
        boolean changed = !fold.equals(layout) || foldLeading != leading || foldTop != top || dockedTools != dockTools;
        fold = layout;
        foldLeading = leading;
        foldTop = top;
        dockedTools = dockTools;
        if (changed && homeStage != null) {
            boolean wasMoving = capsuleMoving;
            resetCapsuleMotion();
            arrangeHome();
            if (wasMoving) refresh();
        }
        dashboard.adapt(layout);
    }

    private int capsuleWidth(boolean open) {
        if (editingArea != null && !fold.wide()) return -1;
        if (!open && !landscape) return dp(270);
        if (!fold.wide() || fold.tabletop()) return -1;
        int available = homeStage == null ? 0 : homeStage.getWidth();
        return available > 0 ? Math.min(available, dp(memoryExpanded ? 475 : 370)) : -1;
    }

    private void arrangeHome() {
        if (homeStage == null) return;
        boolean side = fold.adjacent();
        boolean table = fold.tabletop();
        homeStage.setOrientation(side ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        homeStage.setGravity(side ? Gravity.BOTTOM : Gravity.CENTER_HORIZONTAL);
        boolean full = largeMap || (!fold.wide() && landscape);
        previewSpace.setVisibility(side || table || full ? View.GONE : View.VISIBLE);
        previewSpace.setLayoutParams(new LinearLayout.LayoutParams(1, 0, 1));
        lowerSpace.setVisibility(table ? View.VISIBLE : View.GONE);
        lowerSpace.setLayoutParams(new LinearLayout.LayoutParams(1, 0, 1));
        hingeSpace.setVisibility(fold.book() || table ? View.VISIBLE : View.GONE);
        LinearLayout.LayoutParams mapSize, capsuleSize;
        if (side) {
            int usable = homeStage.getWidth();
            int fixedWidth = fold.book() ? Math.max(dp(120), fold.hingeStart() - foldLeading - dp(7)) : 0;
            int fixedCapsule = fold.book() ? 0 : usable > 0 ? Math.min(dp(memoryExpanded ? 475 : 370), usable * 45 / 100) : dp(320);
            mapSize = new LinearLayout.LayoutParams(fixedWidth, full ? -1 : dp(207), fold.book() ? 0 : 1);
            capsuleSize = new LinearLayout.LayoutParams(fixedCapsule, -2, fold.book() ? 1 : 0);
            capsuleSize.leftMargin = dp(16);
            hingeSpace.setLayoutParams(new LinearLayout.LayoutParams(Math.max(0, fold.hingeEnd() - fold.hingeStart()), 1));
        } else if (table) {
            int upper = Math.max(dp(100), fold.hingeStart() - foldTop - homeStage.getTop() - dp(8));
            mapSize = new LinearLayout.LayoutParams(-1, upper);
            capsuleSize = new LinearLayout.LayoutParams(capsuleWidth(expanded || editingArea != null), -2);
            hingeSpace.setLayoutParams(new LinearLayout.LayoutParams(1, Math.max(0, fold.hingeEnd() - fold.hingeStart()) + dp(16)));
        } else {
            int mapWidth = fold.wide() && !full && homeStage.getWidth() > 0 ? Math.min(homeStage.getWidth(), dp(430)) : -1;
            mapSize = new LinearLayout.LayoutParams(mapWidth, full ? 0 : previewHeight, full ? 1 : 0);
            capsuleSize = new LinearLayout.LayoutParams(capsuleWidth(expanded || memoryExpanded || routes.active() || editingArea != null), -2);
            capsuleSize.topMargin = dp(16);
        }
        capsuleSize.gravity = side ? Gravity.BOTTOM : Gravity.CENTER_HORIZONTAL;
        mapSize.gravity = side ? Gravity.BOTTOM : Gravity.CENTER_HORIZONTAL;
        mapArea.setLayoutParams(mapSize);
        addressCapsule.setLayoutParams(capsuleSize);
        mapGrip.setVisibility(editingArea == null && !table && (!landscape || side) ? View.VISIBLE : View.GONE);
        if (dockedTools && mapTools.getParent() != activity.mapRail()) {
            mapArea.removeView(mapTools);
            activity.mapRail().addView(mapTools, new FrameLayout.LayoutParams(dp(48), -2));
            mapZoomControls.removeView(compass);
            mapTools.addView(compass, 0, new LinearLayout.LayoutParams(dp(46), dp(46)));
        } else if (!dockedTools && mapTools.getParent() != mapArea) {
            activity.mapRail().removeView(mapTools);
            mapTools.removeView(compass);
            mapZoomControls.addView(compass, 0, new LinearLayout.LayoutParams(dp(46), dp(46)));
            var size = new LinearLayout.LayoutParams(dp(48), -2);
            size.rightMargin = dp(8);
            mapArea.addView(mapTools, 0, size);
        }
    }

    private void resizeMapWith(View grip) {
        grip.setOnTouchListener(new View.OnTouchListener() {
            float startY;
            int startHeight;
            boolean moved;

            @Override public boolean onTouch(View view, android.view.MotionEvent event) {
                switch (event.getActionMasked()) {
                    case android.view.MotionEvent.ACTION_DOWN -> {
                        startY = event.getRawY();
                        startHeight = mapArea.getHeight();
                        moved = false;
                        return true;
                    }
                    case android.view.MotionEvent.ACTION_MOVE -> {
                        float difference = startY - event.getRawY();
                        if (Math.abs(difference) > dp(8)) moved = true;
                        if (moved) {
                            int max = Math.max(dp(175), home.getHeight() - dp(225));
                            previewHeight = Math.max(dp(175), Math.min(max, startHeight + Math.round(difference)));
                            setMapExpanded(false);
                        }
                        return true;
                    }
                    case android.view.MotionEvent.ACTION_UP -> {
                        if (!moved) view.performClick();
                        return true;
                    }
                    case android.view.MotionEvent.ACTION_CANCEL -> { return true; }
                    default -> { return false; }
                }
            }
        });
    }

    private void toggleAddress() {
        animateHomeBounds();
        expanded = !expanded;
        effects.haptic(address);
        refresh();
    }

    private void parkingMemory() {
        ParkingMemory.Entry entry = memory.active();
        if (entry != null && !landscape && mapVisible()) {
            memoryExpanded = !memoryExpanded;
            if (!memoryExpanded) renderMemory(entry);
            refresh();
        } else if (entry != null) showEntry(entry);
        else if (currentPoint() != null) edit(null);
        else dialog().setTitle(tr("泊車記憶", "Parking memory"))
            .setMessage(tr("開啟定位，或者長按地圖選擇泊車點。", "Enable location or touch and hold on the map to choose the parking point."))
            .setNeutralButton(tr("泊車記錄", "Parking history"), (d, w) -> history())
            .setPositiveButton(tr("定位", "Locate"), (d, w) -> locate()).show();
    }

    private void edit(ParkingMemory.Entry entry) {
        ParkingMemory.Point point = entry == null ? currentPoint() : entry.point();
        if (point == null) return;
        LinearLayout fields = column();
        fields.setPadding(dp(20), dp(4), dp(20), 0);
        EditText place = input(tr("地址或地點", "Address or place"), entry == null ? addressFor(point) : entry.address(), 240);
        EditText floor = input(tr("樓層，例如 B2", "Floor, e.g. B2"), entry == null ? "" : entry.floor(), 24);
        EditText bay = input(tr("車位號碼", "Parking bay"), entry == null ? "" : entry.bay(), 40);
        fields.addView(place);
        fields.addView(floor);
        fields.addView(bay);
        android.widget.CheckBox confirmed = new android.widget.CheckBox(activity);
        if (entry != null && entry.pressure() != null && entry.pressure().confirmed() == null) {
            confirmed.setText(tr("確認氣壓推算樓層", "Confirm estimated floor"));
            confirmed.setTextColor(ink());
            fields.addView(confirmed);
        }
        dialog().setTitle(entry == null ? tr("記低泊車", "Save parking") : tr("編輯泊車記錄", "Edit parking record"))
            .setView(fields).setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("儲存", "Save"), (d, w) -> {
                try {
                    String name = place.getText().toString().trim();
                    if (name.isEmpty()) name = coordinates(point);
                    String level = floor.getText().toString().trim(), spot = bay.getText().toString().trim();
                    ParkingMemory.Entry saved;
                    if (entry == null) saved = memory.park(point, name, level, spot);
                    else {
                        saved = entry.details(name, level, spot);
                        if (confirmed.isChecked() || !level.equals(entry.floor())) saved = saved.confirmFloor();
                        memory.update(saved);
                    }
                    selected = null;
                    selectedAreaId = null;
                    layerPoint = null;
                    if (map != null && entry == null) map.center(point, 17);
                    updateParking();
                    effects.haptic(memoryButton);
                    if (saved.active()) askParkingNotifications();
                    showEntry(saved);
                } catch (IOException e) {
                    saveFailed();
                }
            }).show();
    }

    void history() {
        List<ParkingMemory.Entry> entries = memory.snapshot().entries();
        AlertDialog.Builder dialog = dialog().setTitle(tr("泊車記錄", "Parking history"))
            .setNegativeButton(tr("關閉", "Close"), null);
        if (entries.isEmpty()) dialog.setMessage(tr("儲存泊車位置後，記錄會喺呢度出現。", "Saved parking locations appear here."));
        else dialog.setItems(entries.stream().map(entry -> entry.address() + " · " + date(entry.parkedAt()))
            .toArray(String[]::new), (d, which) -> showEntryDetails(entries.get(which)));
        dialog.setNeutralButton(tr("停車場", "Parking areas"), (d, which) -> parkingAreas());
        dialog.show();
    }

    private ParkingArea selectedParkingArea(ParkingMemory.Entry active) {
        if (selectedAreaId != null) {
            for (ParkingArea area : memory.snapshot().areas()) if (area.id().equals(selectedAreaId)) return area;
        }
        if (selected == null) return active == null ? null : memory.areaFor(active.id());
        for (ParkingArea area : memory.snapshot().areas()) {
            if (!area.boundary().isEmpty() && area.covers(selected)) return area;
        }
        for (ParkingMemory.Entry entry : memory.snapshot().entries()) {
            if (entry.point().equals(selected)) return memory.areaFor(entry.id());
        }
        return null;
    }

    private void parkingAreas() {
        List<ParkingArea> areas = memory.snapshot().areas();
        AlertDialog.Builder list = dialog().setTitle(tr("停車場", "Parking areas")).setNegativeButton(tr("關閉", "Close"), null);
        if (areas.isEmpty()) list.setMessage(tr("儲存泊車位置後會自動整理停車場。", "Parking areas are learned from saved parking locations."));
        else list.setItems(areas.stream().map(area -> area.displayName() + " · " + area.members().size())
            .toArray(String[]::new), (d, which) -> areaActions(areas.get(which)));
        list.show();
    }

    private void areaActions(ParkingArea original) {
        ParkingArea area = memory.snapshot().areas().stream().filter(item -> item.id().equals(original.id())).findFirst().orElse(null);
        if (area == null) return;
        dialog().setTitle(area.displayName()).setItems(new String[]{
            tr("泊車記錄", "Parking records"), tr("喺地圖顯示", "Show on map"),
            tr("繪製停車場範圍", "Draw parking boundary"), tr("更改名稱", "Rename area"),
            tr("清除手繪範圍", "Clear drawn boundary")
        }, (d, which) -> {
            switch (which) {
                case 0 -> areaRecords(area);
                case 1 -> {
                    focusPoint(area.center(), area.displayName());
                    selectedAreaId = area.id();
                    if (!area.boundary().isEmpty()) map.fit(area.boundary());
                    refresh();
                }
                case 2 -> beginBoundaryDraw(area);
                case 3 -> {
                    EditText name = input(tr("停車場名稱", "Parking area name"), area.name(), 240);
                    dialog().setTitle(tr("更改名稱", "Rename area")).setView(name)
                        .setNegativeButton(tr("取消", "Cancel"), null)
                        .setPositiveButton(tr("儲存", "Save"), (sheet, action) -> updateArea(area, name.getText().toString().trim(), area.boundary())).show();
                }
                case 4 -> {
                    if (area.boundary().isEmpty()) return;
                    dialog().setTitle(tr("清除手繪範圍？", "Clear drawn boundary?"))
                        .setNegativeButton(tr("取消", "Cancel"), null)
                        .setPositiveButton(tr("清除", "Clear"), (sheet, action) -> updateArea(area, area.name(), List.of())).show();
                }
                default -> {}
            }
        }).setNegativeButton(tr("關閉", "Close"), null).show();
    }

    private void areaRecords(ParkingArea area) {
        List<ParkingMemory.Entry> records = memory.snapshot().entries().stream().filter(entry -> area.members().contains(entry.id())).toList();
        var list = dialog().setTitle(area.displayName()).setNegativeButton(tr("關閉", "Close"), null);
        if (records.isEmpty()) list.setMessage(tr("未有泊車記錄", "No parking records"));
        else list.setItems(records.stream().map(entry -> date(entry.parkedAt()) + (entry.floor().isBlank() ? "" : " · " + entry.floor()))
            .toArray(String[]::new), (d, which) -> showEntryDetails(records.get(which)));
        list.show();
    }

    private void beginBoundaryDraw(ParkingArea area) {
        activity.showDrivingMap();
        revealMap();
        expandedBeforeBoundary = expanded;
        mapExpandedBeforeBoundary = largeMap;
        follow = false;
        followPosition = false;
        editingArea = area;
        activity.boundaryBack(true);
        memoryExpanded = false;
        capsuleSummary.setVisibility(View.GONE);
        addressRow.setVisibility(View.GONE);
        memoryPane.setVisibility(View.GONE);
        routeStatus.setVisibility(View.GONE);
        addressCapsule.setMinimumHeight(0);
        var size = addressCapsule.getLayoutParams();
        size.width = ViewGroup.LayoutParams.MATCH_PARENT;
        addressCapsule.setLayoutParams(size);
        boundaryUndoHistory.clear();
        boundaryToolbar.setVisibility(View.VISIBLE);
        mapTools.setVisibility(View.INVISIBLE);
        setMapExpanded(true);
        if (area.boundary().isEmpty()) map.center(area.center(), 17.8);
        else map.fit(area.boundary());
        updateBoundary(area.boundary());
    }

    private void updateBoundary(List<ParkingMemory.Point> vertices) {
        boundaryDraft = List.copyOf(vertices);
        map.boundaryEditor(boundaryDraft, this::changeVertex);
        boolean valid = ParkingArea.valid(boundaryDraft);
        boundaryUndo.setEnabled(!boundaryUndoHistory.isEmpty());
        boundaryAdd.setEnabled(boundaryDraft.size() < ParkingArea.MAX_VERTICES);
        boundarySave.setEnabled(valid);
        boundarySave.setAlpha(valid ? 1 : .45f);
        updateText(boundaryHint, boundaryDraft.size() >= 3 && !valid
            ? tr("範圍不可交叉或過小", "Boundary cannot cross itself or be too small")
            : tr("移動地圖對準中心，再加點", "Move the map to the crosshair, then add a point") + " · " + boundaryDraft.size());
    }

    private void changeVertex(int index, ParkingMemory.Point point, boolean insert) {
        if (editingArea == null || (insert && boundaryDraft.size() >= ParkingArea.MAX_VERTICES)) return;
        if (boundaryUndoHistory.size() >= 120) boundaryUndoHistory.removeFirst();
        boundaryUndoHistory.addLast(boundaryDraft);
        List<ParkingMemory.Point> vertices = new ArrayList<>(boundaryDraft);
        if (insert) vertices.add(index, point);
        else vertices.set(index, point);
        updateBoundary(vertices);
    }

    private boolean updateArea(ParkingArea area, String name, List<ParkingMemory.Point> vertices) {
        try {
            memory.editArea(area.id(), name, vertices);
            displayedMemory = null;
            return true;
        } catch (IOException error) {
            saveFailed();
            return false;
        }
    }

    private void saveBoundary() {
        if (editingArea == null || !ParkingArea.valid(boundaryDraft)) return;
        String areaId = editingArea.id();
        ParkingMemory.Point center = editingArea.center();
        String name = editingArea.displayName();
        if (updateArea(editingArea, editingArea.name(), boundaryDraft)) {
            endBoundaryDraw();
            selectedAreaId = areaId;
            selected = center;
            layerPoint = new MapCatalog.Site(center, name, "", "", 0, "");
            refresh();
        }
    }

    boolean endBoundaryDraw() {
        if (editingArea == null) return false;
        editingArea = null;
        activity.boundaryBack(false);
        boundaryUndoHistory.clear();
        boundaryDraft = List.of();
        map.boundaryEditor(List.of(), null);
        boundaryToolbar.setVisibility(View.GONE);
        mapTools.setVisibility(View.VISIBLE);
        addressRow.setVisibility(View.VISIBLE);
        expanded = expandedBeforeBoundary;
        setMapExpanded(mapExpandedBeforeBoundary);
        refresh();
        return true;
    }

    boolean boundaryEditing() { return editingArea != null; }

    void openParking() {
        ParkingMemory.Entry entry = memory.active();
        if (entry != null) showEntry(entry);
        else history();
    }

    private void showEntry(ParkingMemory.Entry entry) {
        if (entry.active() && mapVisible() && !landscape) {
            memoryExpanded = true;
            renderMemory(entry);
            return;
        }
        showEntryDetails(entry);
    }

    private void showEntryDetails(ParkingMemory.Entry entry) {
        ScrollView scroller = new ScrollView(activity);
        LinearLayout details = column();
        details.setPadding(dp(20), dp(4), dp(20), dp(6));
        scroller.addView(details);
        TextView text = label(entry.address() + "\n" + date(entry.parkedAt())
            + (entry.active() ? " · " + duration(entry.parkedAt()) : "\n" + tr("離場 ", "Departed ") + date(entry.departedAt()))
            + (entry.floor().isEmpty() ? "" : "\n" + tr("樓層 ", "Floor ") + entry.floor())
            + (entry.bay().isEmpty() ? "" : "  " + tr("車位 ", "Bay ") + entry.bay()), 16, false);
        text.setTextIsSelectable(true);
        details.addView(text);
        AlertDialog dialog = dialog().setTitle(tr("泊車記憶", "Parking memory"))
            .setView(scroller).setNegativeButton(tr("關閉", "Close"), null).create();
        for (int i = 0; i < entry.photos().size(); i++) {
            final int index = i;
            details.addView(control(tr("查看相片 ", "View photo ") + (i + 1), () -> showPhoto(entry, index, dialog)));
        }
        if (entry.photos().size() < ParkingMemory.MAX_PHOTOS) {
            details.addView(control(tr("加入相片", "Add photo"), () -> {
                dialog.dismiss();
                choosePhoto(entry);
            }));
        }
        details.addView(control(tr("編輯地址、樓層及車位", "Edit address, floor and bay"), () -> {
            dialog.dismiss();
            edit(entry);
        }));
        ParkingArea area = memory.areaFor(entry.id());
        if (area != null) details.addView(control(tr("停車場範圍", "Parking area"), () -> areaActions(area)));
        details.addView(control(tr("尋車導航", "Directions to car"), () -> navigate(entry.point(), entry.address())));
        details.addView(control(tr("分享尋車位置", "Share car location"), () -> shareParking(entry)));
        if (entry.active()) details.addView(control(tr("標記離場", "Mark as departed"), () -> {
            try {
                memory.update(entry.leave(System.currentTimeMillis()));
                updateParking();
                dialog.dismiss();
            } catch (IOException e) { saveFailed(); }
        }));
        else details.addView(control(tr("喺地圖顯示", "Show on map"), () -> {
            dialog.dismiss();
            activity.showDrivingMap();
            map.center(entry.point(), 17);
            select(entry.point());
        }));
        details.addView(control(tr("刪除記錄", "Delete record"), () -> dialog()
            .setTitle(tr("刪除泊車記錄？", "Delete parking record?"))
            .setMessage(tr("位置、樓層同相片會一併移除。", "The location, floor and photos will be removed."))
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("刪除", "Delete"), (d, w) -> {
                try {
                    memory.remove(entry.id());
                    updateParking();
                    dialog.dismiss();
                } catch (IOException e) { saveFailed(); }
            }).show()));
        dialog.show();
    }

    private void showPhoto(ParkingMemory.Entry entry, int index, AlertDialog details) {
        byte[] data = Base64.decode(entry.photos().get(index), Base64.NO_WRAP);
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeByteArray(data, 0, data.length, options);
        if (options.outWidth <= 0 || options.outHeight <= 0 || options.outWidth > 1280 || options.outHeight > 1280) {
            toast(tr("相片未能讀取", "Photo could not be opened"));
            return;
        }
        options.inJustDecodeBounds = false;
        ImageView image = new ImageView(activity);
        image.setAdjustViewBounds(true);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        image.setMaxHeight(dp(440));
        image.setImageBitmap(BitmapFactory.decodeByteArray(data, 0, data.length, options));
        dialog().setTitle(tr("泊車相片", "Parking photo")).setView(image)
            .setNegativeButton(tr("關閉", "Close"), null)
            .setPositiveButton(tr("辨識車位", "Recognize parking bay"), (d, w) -> recognize(entry, data, details))
            .setNeutralButton(tr("移除相片", "Remove photo"), (d, w) -> {
                ArrayList<String> photos = new ArrayList<>(entry.photos());
                photos.remove(index);
                try {
                    ParkingMemory.Entry edited = entry.withPhotos(photos);
                    memory.update(edited);
                    if (details != null) details.dismiss();
                    showEntry(edited);
                } catch (IOException e) { saveFailed(); }
            }).show();
    }

    private void choosePhoto(ParkingMemory.Entry entry) {
        dialog().setTitle(tr("加入相片", "Add photo"))
            .setItems(new String[]{tr("相片圖庫", "Photo library"), tr("拍攝相片", "Take a photo")}, (d, option) -> {
                photoEntry = entry.id();
                if (option == 0) {
                    launch(new Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*"), PICK_PHOTO);
                    return;
                }
                // The app also declares CAMERA for plate OCR, so the camera intent needs its grant.
                if (activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                    activity.requestPermissions(new String[]{Manifest.permission.CAMERA}, CAPTURE_PHOTO);
                } else capturePhoto();
            })
            .setNegativeButton(tr("返回", "Back"), (d, w) -> showEntry(entry)).show();
    }

    private void capturePhoto() {
        File directory = new File(activity.getCacheDir(), "parking-capture");
        try {
            if (!directory.isDirectory() && !directory.mkdirs()) throw new IOException("No capture directory");
            File destination = File.createTempFile("parking-", ".jpg", directory);
            captureName = destination.getName();
            Uri uri = FileProvider.getUriForFile(activity, activity.getPackageName() + ".updates", destination);
            Intent capture = new Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            capture.setClipData(ClipData.newRawUri("Parking photo", uri));
            if (!launch(capture, CAPTURE_PHOTO)) {
                destination.delete();
                captureName = null;
                photoEntry = null;
            }
        } catch (IOException | IllegalArgumentException e) {
            toast(tr("未能準備相片檔案", "Could not prepare the photo file"));
        }
    }

    void result(int request, int result, Intent data) {
        if (request == PICK_PHOTO || request == CAPTURE_PHOTO) {
            String id = photoEntry;
            File capture = captureName == null ? null : new File(activity.getCacheDir(), "parking-capture/" + captureName);
            photoEntry = null;
            captureName = null;
            ParkingMemory.Entry entry = id == null ? null : memory.find(id);
            if (entry == null || result != MainActivity.RESULT_OK) {
                if (capture != null) capture.delete();
                if (entry != null) showEntry(entry);
                return;
            }
            files.execute(() -> importPhoto(data, id, capture));
        } else if (result == MainActivity.RESULT_OK && data != null && data.getData() != null) {
            if (request == EXPORT || request == EXPORT_IOS) exportTo(data.getData(), request == EXPORT_IOS);
            if (request == IMPORT) importFrom(data.getData());
        }
    }

    private void importPhoto(Intent data, String id, File capture) {
        try {
            ImageDecoder.Source source = null;
            if (capture != null && capture.length() > 0) source = ImageDecoder.createSource(capture);
            else if (data != null && data.getData() != null) {
                source = ImageDecoder.createSource(activity.getContentResolver(), data.getData());
            }
            Bitmap photo;
            if (source != null) {
                photo = ImageDecoder.decodeBitmap(source, (decoder, info, src) -> {
                    int width = info.getSize().getWidth(), height = info.getSize().getHeight();
                    float scale = Math.min(1f, 1280f / Math.max(width, height));
                    decoder.setTargetSize(Math.max(1, Math.round(width * scale)), Math.max(1, Math.round(height * scale)));
                    decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
                });
            } else {
                Bundle extras = data == null ? null : data.getExtras();
                photo = extras == null ? null : extras.getParcelable("data", Bitmap.class);
            }
            if (photo == null) throw new IOException("No image");
            ByteArrayOutputStream encoded = new ByteArrayOutputStream();
            for (int quality : new int[]{88, 72, 55, 38}) {
                encoded.reset();
                if (!photo.compress(Bitmap.CompressFormat.JPEG, quality, encoded)) throw new IOException("Image conversion failed");
                if (encoded.size() <= ParkingMemory.MAX_PHOTO_BYTES) break;
            }
            photo.recycle();
            if (encoded.size() > ParkingMemory.MAX_PHOTO_BYTES) throw new IOException("Image too large");
            String jpeg = Base64.encodeToString(encoded.toByteArray(), Base64.NO_WRAP);
            post(() -> attachPhoto(id, jpeg));
        } catch (IOException | RuntimeException e) {
            post(() -> toast(tr("相片未能儲存", "Photo could not be saved")));
        } finally {
            if (capture != null) capture.delete();
        }
    }

    private void attachPhoto(String id, String jpeg) {
        ParkingMemory.Entry entry = memory.find(id);
        if (entry == null || entry.photos().size() >= ParkingMemory.MAX_PHOTOS) return;
        ArrayList<String> photos = new ArrayList<>(entry.photos());
        photos.add(jpeg);
        try {
            ParkingMemory.Entry edited = entry.withPhotos(photos);
            memory.update(edited);
            showEntry(edited);
        } catch (IOException e) { saveFailed(); }
    }

    void settingsRows(SettingsList list) {
        list.group();
        list.row(tr("我嘅車藍牙", "My car Bluetooth"), this::bluetooth);

        list.group(tr("語言", "Language"));
        String language = SwiftStrings.LANGUAGES.getOrDefault(memory.snapshot().language(), "");
        list.row(tr("語言", "Language"), language, 0, () -> preference(false));

        list.group();
        list.row(tr("交通相機", "Traffic cameras"), "", R.drawable.ic_notification, this::cameraOptions);

        list.group();
        list.row(tr("目的地", "Destinations"), "", R.drawable.ic_locate, routes::destinations);

        list.group();
        list.disclosure(tr("外觀", "Appearance"), items -> {
            items.row(tr("顏色組別", "Color group"), this::colorOptions);
            items.row(tr("外觀模式", "Appearance mode"), () -> preference(true));
            items.row(tr("光球效果", "Orb effects"), this::orbOptions);
        });

        list.group();
        list.disclosure(tr("音效與觸感", "Sound and haptics"), items -> {
            option(items, tr("駕駛狀態音效", "Driving status sounds"), "effects", false);
            option(items, tr("操作觸感", "Haptic feedback"), "haptics", true);
        });

        list.group(tr("資料與診斷", "Data & Diagnostics"));
        list.row(tr("到訪記錄設定", "Visit Recording"), this::recordingPreferences);
        list.row(tr("資料備份", "Backup & Restore"), this::backups);
        list.row(tr("性能測試", "Performance Check"), dashboard::performance);

        list.group();
        list.disclosure(tr("地圖", "Map"), items -> {
            var options = journeys.options();
            items.toggle(tr("高頻率地圖追蹤", "High-frequency map tracking"),
                options.getBoolean("highFrequencyTracking", false), checked -> {
                    options.edit().putBoolean("highFrequencyTracking", checked).apply();
                    if (visible && onMap) startLocationWatch();
                });
            items.note(tr("開啟後地圖視角更新更流暢，但會增加耗電。關閉後更新頻率降低，延長電池壽命。",
                "More frequent map updates make tracking smoother and use more battery."));
            items.picker(tr("追蹤動畫", "Tracking animation"),
                new String[]{tr("標準", "Standard"), tr("柔軟", "Smooth")},
                options.getBoolean("softMapTracking", false) ? 1 : 0,
                mode -> options.edit().putBoolean("softMapTracking", mode == 1).apply());
            option(items, tr("卡爾曼濾波", "Kalman smoothing"), "smoothSpeed", true);
            items.note(tr("開啟後時速顯示會更平滑，數字輪播動畫更連續。關閉則使用原始 GPS 數據。",
                "Smooths the speed display. When off, the display uses raw GPS speed."));
            option(items, tr("出發時顯示預測", "Suggest a destination when leaving"), "autoPrediction", true);
            items.row(tr("地圖設定", "Map settings"), this::mapOptions);
            items.row(tr("背景駕駛狀態", "Background driving status"), this::toggleTracking);
        });

        list.group();
        list.disclosure(tr("泊車功能", "Parking features"), items -> {
            var options = journeys.options();
            items.toggle(tr("自動記低泊車及離場", "Automatic parking and departure"),
                options.getBoolean("autoParking", false), checked -> {
                    options.edit().putBoolean("autoParking", checked).apply();
                    if (checked && !DrivingService.running()) toast(tr("請開啟背景駕駛狀態", "Start background driving status"));
                });
            items.toggle(tr("泊車計時提醒", "Parking reminders"), options.getBoolean("parkingReminders", true), checked -> {
                options.edit().putBoolean("parkingReminders", checked).apply();
                updateParking();
            });
            items.row(tr("設定氣壓參考樓層", "Set barometer reference floor"), this::floorReference);
            items.row(tr("停車場", "Parking areas"), this::parkingAreas);
            items.row(tr("泊車記錄", "Parking history"), this::history);
        });

        list.group();
        list.row(tr("泊車咪錶", "Parking meters"), () -> layers.meterOptions());

        list.group();
        list.row("Assetto Corsa", dashboard::connection);
        list.row(tr("時速顯示效果", "Speed display effects"), dashboard::options);

        list.group();
        list.row(tr("加入泊車小工具", "Add parking widget"), this::pinWidget);
        list.row(tr("關於 Gorilla Leading", "About Gorilla Leading"), this::about);
    }

    private void pinWidget() {
        var manager = android.appwidget.AppWidgetManager.getInstance(activity);
        if (!manager.isRequestPinAppWidgetSupported()) {
            toast(tr("可喺主畫面嘅小工具列表加入。", "Add Gorilla Leading from your launcher’s widget list."));
            return;
        }
        manager.requestPinAppWidget(new android.content.ComponentName(activity, ParkingWidget.class), null, null);
    }

    private void about() {
        dialog().setTitle("Gorilla Leading " + BuildConfig.VERSION_NAME)
            .setMessage(tr("泊車記憶、地圖同時速儀表", "Parking memory, maps and driving instruments"))
            .setPositiveButton(tr("關閉", "Close"), null)
            .setNeutralButton(tr("地圖資料", "Map data"), (d, w) -> openUri("https://www.openstreetmap.org/copyright")).show();
    }

    private void option(SettingsList list, String title, String key, boolean initial) {
        var options = journeys.options();
        list.toggle(title, options.getBoolean(key, initial), value -> options.edit().putBoolean(key, value).apply());
    }

    private void mapOptions() {
        activity.openDrivingSettings(tr("地圖設定", "Map settings"), list -> {
            list.group(tr("地圖模式", "Map mode"));
            List<String> names = new ArrayList<>(List.of(tr("光球", "Orbs"), tr("標準地圖", "Standard map")));
            if (StreetMap.satelliteAvailable()) names.add(tr("衛星地圖", "Satellite map"));
            list.choices(names.toArray(String[]::new), mapMode, mode -> {
                mapMode = mode;
                if (mode != 2) setMapExpanded(false);
                applyMapMode();
            });
            list.group(tr("地圖方向", "Map heading"));
            list.choices(headingNames(), headingMode, this::chooseHeading);
        });
    }

    private String[] headingNames() {
        return new String[]{tr("朝北", "North up"), tr("跟隨行車方向", "Follow driving direction"),
            tr("持續跟隨", "Follow phone heading")};
    }

    private void cycleHeading() {
        chooseHeading((headingMode + 1) % 3);
        toast(headingNames()[headingMode]);
    }

    private void chooseHeading(int mode) {
        headingMode = mode;
        journeys.options().edit().putInt("headingMode", mode).apply();
        phoneHeading.active(mode == 2 && mapVisible());
        if (mode == 0) applyHeading(0);
        else if (mode == 1 && DrivingLocation.fresh(latest, 12_000) && latest.hasBearing()) applyHeading(latest.getBearing());
    }

    private void applyHeading(double value) {
        if (value != 0 && Math.abs((value - currentHeading + 540) % 360 - 180) < 2) return;
        currentHeading = value;
        if (map != null) map.heading(value);
        if (compass != null) compass.setRotation((float) -value);
    }

    private void cycleMapMode() {
        if (editingArea != null) {
            mapMode = mapMode == 2 ? 1 : StreetMap.satelliteAvailable() ? 2 : 1;
            applyMapMode();
            return;
        }
        mapMode = (mapMode + 1) % (StreetMap.satelliteAvailable() ? 3 : 2);
        if (mapMode != 2) setMapExpanded(false);
        applyMapMode();
    }

    private void revealMap() {
        if (mapMode == 0) {
            mapMode = 1;
            applyMapMode();
        }
    }

    private void applyMapMode() {
        journeys.options().edit().putInt("mapMode", mapMode).apply();
        if (mapFrame == null) return;
        mapFrame.setVisibility(mapMode == 0 ? View.INVISIBLE : View.VISIBLE);
        map.satellite(mapMode == 2);
        refreshMapAttribution();
        map.active(mapVisible());
        layers.visibility(mapVisible());
        phoneHeading.active(headingMode == 2 && mapVisible());
        applyHeading(currentHeading);
    }

    private void refreshMapAttribution() {
        if (credits == null || map == null) return;
        credits.setVisibility(map.googleVisible() ? View.GONE : View.VISIBLE);
        boolean lands = mapMode == 2 && BuildConfig.LANDSD_IMAGERY;
        credits.setText(mapMode == 2 ? (lands ? tr("地政總署影像", "LandsD imagery") : BuildConfig.SATELLITE_ATTRIBUTION) : "© OpenStreetMap");
        android.graphics.drawable.Drawable logo = lands ? activity.getDrawable(R.drawable.lands_department_imagery) : null;
        if (logo != null) logo.setBounds(0, 0, dp(17), dp(17));
        credits.setCompoundDrawables(logo, null, null, null);
        credits.setCompoundDrawablePadding(dp(4));
    }

    private void mapCredits() {
        if (mapMode != 2) {
            openUri("https://www.openstreetmap.org/copyright");
            return;
        }
        if (!BuildConfig.LANDSD_IMAGERY) return;
        dialog().setTitle(tr("影像地圖資料", "Imagery map credits"))
            .setMessage("Map and aerial photographs from Lands Department, HKSAR Government via CSDI Portal.\n\n"
                + "Greater Bay Area Satellite Image 2024 and Pan-Pearl River Delta Satellite Image 2016 from Landsat (NASA / USGS). "
                + "Globe Satellite Image 2001 from MODIS (NASA).")
            .setNegativeButton(tr("關閉", "Close"), null)
            .setPositiveButton(tr("資料來源", "Source"), (d, w) -> openUri("https://portal.csdi.gov.hk/csdi-webpage/apidoc/ImageryMapAPI")).show();
    }

    private void floorReference() {
        var sensors = activity.getSystemService(android.hardware.SensorManager.class);
        if (sensors == null || sensors.getDefaultSensor(android.hardware.Sensor.TYPE_PRESSURE) == null) {
            toast(tr("呢部機未有氣壓感應器，可以手動輸入樓層。", "This device has no pressure sensor. You can enter the floor manually."));
            return;
        }
        EditText field = input(tr("G 層輸入 0，B1 輸入 -1", "Enter 0 for ground or -1 for B1"),
            journeys.options().getString("floorReference", ""), 4);
        field.setInputType(android.text.InputType.TYPE_CLASS_NUMBER | android.text.InputType.TYPE_NUMBER_FLAG_SIGNED);
        dialog().setTitle(tr("參考樓層", "Reference floor")).setView(field)
            .setMessage(tr("以泊車前行駛時嘅氣壓做基準。同一停車場確認兩次以上嘅樓層，可以改善日後估算。",
                "Uses pressure while driving before parking. Two confirmed readings at the same parking area can improve later estimates."))
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setNeutralButton(tr("清除", "Clear"), (d, w) -> journeys.options().edit().remove("floorReference").apply())
            .setPositiveButton(tr("儲存", "Save"), (d, w) -> {
                String value = field.getText().toString().trim();
                if (value.matches("-?[0-9]{1,2}") && Integer.parseInt(value) >= -10 && Integer.parseInt(value) <= 30)
                    journeys.options().edit().putString("floorReference", value).apply();
                else toast(tr("請輸入有效樓層", "Enter a valid floor"));
            }).show();
    }

    private void bluetooth() {
        if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(new String[]{Manifest.permission.BLUETOOTH_CONNECT}, REQUEST_BLUETOOTH);
            return;
        }
        var manager = activity.getSystemService(android.bluetooth.BluetoothManager.class);
        var adapter = manager == null ? null : manager.getAdapter();
        List<android.bluetooth.BluetoothDevice> devices;
        try { devices = adapter == null ? List.of() : List.copyOf(adapter.getBondedDevices()); }
        catch (SecurityException error) { return; }
        String current = journeys.options().getString("carBluetooth", "");
        String[] names = devices.stream().map(device -> {
            String name = device.getName();
            return name == null ? device.getAddress() : name;
        }).toArray(String[]::new);
        int selected = -1;
        for (int i = 0; i < devices.size(); i++) if (devices.get(i).getAddress().equals(current)) selected = i;
        AlertDialog.Builder menu = dialog().setTitle(tr("我嘅車藍牙", "My car Bluetooth"))
            .setNegativeButton(tr("關閉", "Close"), null);
        if (devices.isEmpty()) menu.setMessage(tr("先喺 Android 設定配對你架車。", "Pair your car in Android settings first."))
            .setPositiveButton(tr("藍牙設定", "Bluetooth settings"), (d, w) -> activity.startActivity(new Intent(Settings.ACTION_BLUETOOTH_SETTINGS)));
        else menu.setSingleChoiceItems(names, selected, (d, index) -> {
            journeys.options().edit().putString("carBluetooth", devices.get(index).getAddress()).apply();
            d.dismiss();
        });
        if (!current.isEmpty()) menu.setNeutralButton(tr("清除選擇", "Clear selection"),
            (d, w) -> journeys.options().edit().remove("carBluetooth").apply());
        menu.show();
    }

    private void cameraOptions() {
        activity.openDrivingSettings(tr("交通相機", "Traffic cameras"), list -> {
            var options = journeys.options();
            list.group();
            option(list, tr("接近時提示", "Approach warnings"), "cameraAlerts", false);
            option(list, tr("提示聲", "Alert sound"), "cameraSound", true);
            option(list, tr("讀出限速", "Speak speed limits"), "cameraSpeech", true);
            list.disclosure(tr("語音語言", "Voice language"), languages -> {
                String[] keys = SwiftStrings.LANGUAGES.keySet().toArray(String[]::new);
                String[] names = SwiftStrings.LANGUAGES.values().toArray(String[]::new);
                languages.choices(names, List.of(keys).indexOf(options.getString("cameraLanguage", "system")),
                    which -> options.edit().putString("cameraLanguage", keys[which]).apply());
            });
        });
    }

    private void openTrafficWarning() {
        var warning = TrafficWarnings.get(activity).visible();
        if (warning == null) return;
        var camera = warning.camera();
        String name = english() ? camera.en() : camera.zh();
        focusPoint(camera.point(), name);
        dialog().setTitle(TrafficWarnings.label(camera, english())).setMessage(name)
            .setPositiveButton(tr("關閉", "Close"), null).show();
    }

    private void shareParking(ParkingMemory.Entry entry) {
        String url = "https://www.google.com/maps/search/?api=1&query=" + Uri.encode(coordinates(entry.point()));
        String details = entry.address() + (entry.floor().isEmpty() ? "" : "\n" + entry.floor())
            + (entry.bay().isEmpty() ? "" : " · " + entry.bay()) + "\n" + url;
        Intent share = new Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, details);
        activity.startActivity(Intent.createChooser(share, tr("分享尋車位置", "Share car location")));
    }

    private void recognize(ParkingMemory.Entry entry, byte[] data, AlertDialog details) {
        Bitmap image = BitmapFactory.decodeByteArray(data, 0, data.length);
        if (image == null) return;
        var client = com.google.mlkit.vision.text.TextRecognition.getClient(
            com.google.mlkit.vision.text.latin.TextRecognizerOptions.DEFAULT_OPTIONS);
        client.process(com.google.mlkit.vision.common.InputImage.fromBitmap(image, 0))
            .addOnSuccessListener(result -> {
                if (!attached()) return;
                String output = result.getText().strip();
                if (output.isBlank()) {
                    toast(tr("相片未辨識到文字", "No text recognized in the photo"));
                    return;
                }
                String upper = output.toUpperCase(Locale.ROOT);
                var floor = java.util.regex.Pattern.compile("\\b(B[1-9][0-9]?|G|L[1-9][0-9]?|[1-9][0-9]?F)\\b").matcher(upper);
                var bay = java.util.regex.Pattern.compile("\\b[A-Z]?[0-9]{2,4}[A-Z]?\\b").matcher(upper);
                String suggestedFloor = entry.floor().isBlank() && floor.find() ? floor.group() : entry.floor();
                String suggestedBay = entry.bay().isBlank() && bay.find() ? bay.group() : entry.bay();
                dialog().setTitle(tr("辨識結果", "Recognition result"))
                    .setMessage(output.substring(0, Math.min(700, output.length())))
                    .setNegativeButton(tr("取消", "Cancel"), null)
                    .setPositiveButton(tr("核對並編輯", "Review and edit"), (d, w) -> {
                        if (details != null) details.dismiss();
                        edit(entry.details(entry.address(), suggestedFloor, suggestedBay));
                    }).show();
            }).addOnFailureListener(error -> { if (attached()) toast(tr("辨識暫未完成", "Recognition unavailable")); })
            .addOnCompleteListener(result -> { image.recycle(); client.close(); });
    }

    private void colorOptions() {
        String[] keys = {"classic", "time", "concept", "dark", "f"};
        String[] names = {tr("經典光球", "Classic orbs"), tr("時程光球", "Time-based orbs"), "M3 Concept", "Dark Knight", "F Mode"};
        int selected = List.of(keys).indexOf(journeys.options().getString("colorGroup", "classic"));
        dialog().setTitle(tr("顏色組別", "Color group")).setSingleChoiceItems(names, selected, (d, which) -> {
            journeys.options().edit().putString("colorGroup", keys[which]).putBoolean("fMode", which == 4).apply();
            d.dismiss();
            activity.recreate();
        }).setNegativeButton(tr("取消", "Cancel"), null).show();
    }

    private void orbOptions() {
        var preferences = journeys.options();
        dialog().setTitle(tr("光球效果", "Orb effects")).setSingleChoiceItems(
            new String[]{tr("標準", "Standard"), tr("暖色", "Warm"), tr("青綠", "Jade"),
                tr("清藍", "Aqua"), tr("柔綠", "Soft green")},
            preferences.getInt("orbPreset", 0), (d, which) -> {
                preferences.edit().putInt("orbPreset", which).apply();
                d.dismiss();
                activity.recreate();
            }).setNegativeButton(tr("取消", "Cancel"), null).show();
    }

    void preference(boolean theme) {
        String[] keys = theme ? new String[]{"system", "light", "dark"} : SwiftStrings.LANGUAGES.keySet().toArray(String[]::new);
        String[] labels = theme ? new String[]{tr("跟隨系統", "System"), tr("淺色", "Light"), tr("深色", "Dark")}
            : java.util.Arrays.stream(keys).map(key -> key.equals("system") ? tr("跟隨系統", "System")
                : SwiftStrings.LANGUAGES.get(key)).toArray(String[]::new);
        ParkingMemory.Snapshot current = memory.snapshot();
        int selected = List.of(keys).indexOf(theme ? current.theme() : current.language());
        dialog().setTitle(theme ? tr("外觀", "Appearance") : tr("語言", "Language"))
            .setSingleChoiceItems(labels, selected, (d, which) -> {
                d.dismiss();
                try {
                    memory.preferences(theme ? keys[which] : current.theme(), theme ? current.language() : keys[which]);
                    activity.recreate();
                } catch (IOException e) { saveFailed(); }
            }).setNegativeButton(tr("取消", "Cancel"), null).show();
    }

    private void backups() {
        activity.openDrivingSettings(tr("資料備份", "Backup & Restore"), list -> {
            list.group();
            list.row(tr("匯出完整備份", "Export full backup"), () -> {
                if (memory.unreadable()) {
                    toast(tr("記錄未能讀取，無法匯出。", "Parking memory could not load for export."));
                    return;
                }
                launch(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/json").putExtra(Intent.EXTRA_TITLE, "GorillaLeading-Android.json"), EXPORT);
            });
            list.row(tr("還原備份", "Restore backup"), () ->
                launch(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), IMPORT));
            list.row(tr("匯出 iOS 相容備份", "Export iOS-compatible backup"), () ->
                dialog().setTitle(tr("匯出 iOS 相容備份", "Export iOS-compatible backup"))
                    .setMessage(tr("會匯出目前泊車嘅相片、泊車歷史、行程、到訪同目的地。歷史相片可用完整 Android 備份保存。",
                        "Includes the current parking photos, parking history, trips, visits and destinations. Use a full Android backup for older photos."))
                    .setNegativeButton(tr("取消", "Cancel"), null)
                    .setPositiveButton(tr("匯出", "Export"), (sheet, button) ->
                        launch(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("application/octet-stream").putExtra(Intent.EXTRA_TITLE, "GorillaLeading-Transfer.gorillabackup"), EXPORT_IOS))
                    .show());
        });
    }

    private void exportTo(Uri uri, boolean ios) {
        journeys.async(() -> ios ? DrivingBackup.createIos(memory, journeys) : DrivingBackup.create(memory, journeys), bytes -> {
            if (!attached()) return;
            files.execute(() -> {
                try (var stream = activity.getContentResolver().openOutputStream(uri, "wt")) {
                    if (stream == null) throw new IOException("No destination");
                    stream.write(bytes);
                } catch (IOException | RuntimeException e) {
                    post(this::saveFailed);
                    return;
                }
                post(() -> toast(tr("備份已匯出", "Backup exported")));
            });
        }, this::saveFailed);
    }

    private void importFrom(Uri uri) {
        files.execute(() -> {
            try (var stream = activity.getContentResolver().openInputStream(uri)) {
                if (stream == null) throw new IOException("No backup");
                DrivingBackup.Payload backup = DrivingBackup.read(stream);
                post(() -> confirmRestore(backup));
            } catch (IOException | org.json.JSONException | RuntimeException e) {
                post(() -> toast(tr("備份損壞，或者格式不相容。", "The backup is damaged or uses an unsupported format.")));
            }
        });
    }

    private void confirmRestore(DrivingBackup.Payload backup) {
        String message = String.format(strings.locale(), tr("泊車記錄 %d 筆", "%d parking records"),
            backup.memory().entries().size());
        if (backup.archive() != null) message += "\n" + String.format(strings.locale(),
            tr("行程 %d 段 · 到訪 %d 筆 · 目的地 %d 個", "%d trips · %d visits · %d destinations"),
            backup.archive().trips().size(), backup.archive().visits().size(), backup.archive().places().size());
        message += "\n\n" + tr("備份會取代呢部機嘅對應資料。", "The backup will replace the corresponding data on this device.");
        dialog().setTitle(tr("還原備份？", "Restore backup?")).setMessage(message)
            .setNegativeButton(tr("取消", "Cancel"), null)
            .setPositiveButton(tr("還原", "Restore"), (d, w) -> {
                activity.stopService(new Intent(activity, DrivingService.class));
                watch.stop();
                AlertDialog progress = dialog().setMessage(tr("還原中…", "Restoring…")).setCancelable(false).show();
                journeys.async(() -> {
                    DrivingBackup.restore(activity, backup, memory, journeys);
                    return true;
                }, restored -> {
                    if (!attached()) return;
                    progress.dismiss();
                    updateParking();
                    toast(tr("備份已還原", "Backup restored"));
                    activity.recreate();
                }, () -> {
                    if (!attached()) return;
                    progress.dismiss();
                    if (visible) watch.start(onMap ? 2500 : 1000);
                    toast(tr("還原未完成。重開 App 會重試。", "Restore incomplete. Reopen the app to retry."));
                });
            }).show();
    }

    void toggleTracking() {
        if (DrivingService.running()) {
            activity.stopService(new Intent(activity, DrivingService.class));
            ui.postDelayed(this::refresh, 200);
        } else if (!DrivingLocation.allowed(activity)) {
            requestLocation(true);
        } else if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            enableAfterNotifications = true;
            activity.requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, REQUEST_NOTIFICATIONS);
        } else startTracking();
    }

    private void startTracking() {
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            toast(tr("請先容許通知，先可以喺鎖屏顯示駕駛狀態。", "Allow notifications to show driving status on the lock screen."));
            return;
        }
        try {
            activity.startForegroundService(new Intent(activity, DrivingService.class).putExtra("english", english()));
            ui.postDelayed(this::refresh, 250);
        } catch (IllegalStateException | SecurityException e) {
            toast(tr("未能開始背景定位", "Background location could not start"));
        }
    }

    private void askParkingNotifications() {
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                && !activity.getPreferences(0).getBoolean("parkingNotificationsRequested", false)) {
            notificationForParking = true;
            activity.getPreferences(0).edit().putBoolean("parkingNotificationsRequested", true).apply();
            activity.requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, REQUEST_NOTIFICATIONS);
        }
    }

    void permission(int request) {
        if (request == REQUEST_LOCATION) {
            boolean tracking = enableAfterLocation;
            enableAfterLocation = false;
            if (DrivingLocation.allowed(activity)) {
                if (visible) watch.start(onMap ? 2500 : 1000);
                if (tracking) toggleTracking();
            } else toast(tr("定位未獲准。仍可長按地圖選點。", "Location denied. You can still touch and hold the map to select a point."));
        } else if (request == REQUEST_NOTIFICATIONS) {
            if (notificationForParking) updateParking();
            notificationForParking = false;
            if (enableAfterNotifications) startTracking();
            enableAfterNotifications = false;
        } else if (request == REQUEST_BLUETOOTH) {
            if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) bluetooth();
            else toast(tr("藍牙權限未獲准", "Bluetooth permission denied"));
        } else if (request == CAPTURE_PHOTO) {
            if (activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) capturePhoto();
            else {
                photoEntry = null;
                toast(tr("相機未獲准。可以由圖庫加入相片。", "Camera access denied. You can add a photo from the library."));
            }
        }
        refresh();
    }

    private void updateParking() {
        DrivingService.showParking(activity, memory.active(), english());
        refresh();
    }

    private void copyPoint() {
        ParkingMemory.Point point = currentPoint();
        if (point == null) { locationUnavailable(); return; }
        activity.getSystemService(ClipboardManager.class).setPrimaryClip(ClipData.newPlainText("Coordinates", coordinates(point)));
    }

    private void navigateCurrent() {
        ParkingMemory.Point point = currentPoint();
        if (point == null) { locationUnavailable(); return; }
        navigate(point, addressFor(point));
    }

    void navigate(ParkingMemory.Point point, String address) { routes.choose(point, address); }

    void externalNavigate(ParkingMemory.Point point, String address) {
        Uri geo = Uri.parse("geo:" + point.latitude() + "," + point.longitude() + "?q="
            + Uri.encode(point.latitude() + "," + point.longitude() + " (" + address + ")"));
        try {
            activity.startActivity(new Intent(Intent.ACTION_VIEW, geo));
        } catch (android.content.ActivityNotFoundException e) {
            openUri("https://www.google.com/maps/dir/?api=1&destination="
                + Uri.encode(point.latitude() + "," + point.longitude()));
        }
    }

    void openUri(String uri) {
        try { activity.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(uri))); }
        catch (android.content.ActivityNotFoundException e) { toast(tr("未有應用程式開啟呢個連結", "No app can open this link")); }
    }

    private boolean launch(Intent intent, int code) {
        try {
            activity.startActivityForResult(intent, code);
            return true;
        } catch (android.content.ActivityNotFoundException | SecurityException e) {
            toast(tr("未能開啟系統選擇器", "Could not open the system picker"));
            return false;
        }
    }

    private ParkingMemory.Point currentPoint() {
        return selected != null ? selected : DrivingLocation.fresh(latest, 30_000) ? point(latest) : null;
    }

    private static ParkingMemory.Point point(Location location) {
        return new ParkingMemory.Point(location.getLatitude(), location.getLongitude());
    }

    String addressFor(ParkingMemory.Point point) {
        if (layerPoint != null && layerPoint.point().equals(point)) return layerPoint.title();
        if (resolvedAddress != null && resolvedPoint != null && meters(resolvedPoint, point) < 45) return resolvedAddress;
        return coordinates(point);
    }

    private static float meters(ParkingMemory.Point a, ParkingMemory.Point b) {
        float[] result = new float[1];
        Location.distanceBetween(a.latitude(), a.longitude(), b.latitude(), b.longitude(), result);
        return result[0];
    }

    private static String coordinates(ParkingMemory.Point point) {
        return String.format(Locale.ROOT, "%.5f, %.5f", point.latitude(), point.longitude());
    }

    String date(long at) {
        Locale language = strings.locale();
        return DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT, language).format(new Date(at));
    }

    private static String duration(long start) {
        return durationMillis(System.currentTimeMillis() - start);
    }

    static String durationMillis(long millis) {
        long seconds = Math.max(0, millis / 1000);
        return String.format(Locale.ROOT, "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60);
    }

    int speed() {
        return DrivingLocation.fresh(latest, 12_000) && latest.hasSpeed()
            ? (int) Math.round(journeys.options().getBoolean("smoothSpeed", true) ? displaySpeed : latest.getSpeed() * 3.6)
            : -1;
    }

    private String speedText() {
        int speed = speed();
        boolean mph = journeys.options().getBoolean("mph", false);
        return (speed < 0 ? "—" : Long.toString(Math.round(speed * (mph ? .621371 : 1)))) + (mph ? " mph" : " km/h");
    }
    int dp(float size) { return Ui.dp(activity, size); }
    int surface() { return dark() ? 0xf127303e : 0xf6ffffff; }
    private int ink() { return dark() ? 0xfff5f7fc : Ui.INK; }
    private int muted() { return dark() ? 0xffb0bbca : Ui.MUTED; }

    LinearLayout column() {
        LinearLayout layout = new LinearLayout(activity);
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    LinearLayout row() {
        LinearLayout layout = new LinearLayout(activity);
        layout.setGravity(Gravity.CENTER_VERTICAL);
        return layout;
    }

    TextView label(String value, int size, boolean bold) {
        TextView view = new TextView(activity);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(ink());
        if (bold) view.setTypeface(null, Typeface.BOLD);
        return view;
    }

    Button control(String title, Runnable action) { return control(title, title, action); }

    Button control(String title, String spoken, Runnable action) {
        Button button = new Button(activity);
        button.setText(title);
        button.setContentDescription(spoken.isEmpty() ? null : spoken);
        button.setTextColor(ink());
        button.setTextSize(15);
        button.setAllCaps(false);
        button.setStateListAnimator(null);
        button.setMinWidth(dp(46));
        button.setMinHeight(dp(46));
        button.setMinimumWidth(dp(46));
        button.setMinimumHeight(dp(46));
        button.setPadding(dp(10), 0, dp(10), 0);
        button.setBackground(Ui.ripple(dp(24), surface()));
        button.setOnClickListener(v -> action.run());
        return button;
    }

    private ImageButton icon(int icon, String description, Runnable action) {
        ImageButton button = new ImageButton(activity);
        button.setImageResource(icon);
        button.setColorFilter(ink());
        button.setContentDescription(description);
        button.setScaleType(ImageView.ScaleType.CENTER);
        button.setBackground(Ui.ripple(dp(24), surface()));
        button.setOnClickListener(v -> action.run());
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(dp(46), dp(46));
        params.topMargin = dp(4);
        button.setLayoutParams(params);
        return button;
    }

    EditText input(String hint, String value, int limit) {
        EditText field = new EditText(activity);
        field.setHint(hint);
        field.setTextColor(ink());
        field.setHintTextColor(muted());
        field.setSingleLine(true);
        field.setFilters(new InputFilter[]{new InputFilter.LengthFilter(limit)});
        field.setText(value);
        return field;
    }

    AlertDialog.Builder dialog() {
        return new AlertDialog.Builder(activity, dark()
            ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert);
    }

    private void post(Runnable run) {
        ui.post(() -> {
            if (!activity.isFinishing() && !activity.isDestroyed()) run.run();
        });
    }

    void toast(String message) { Toast.makeText(activity, message, Toast.LENGTH_SHORT).show(); }

    private void saveFailed() { toast(tr("資料未能儲存。請檢查可用空間。", "Could not save. Check available storage.")); }

    @Override public void close() {
        setVisible(false, false);
        ui.removeCallbacksAndMessages(null);
        tripHistory.close();
        dashboard.close();
        phoneHeading.active(false);
        effects.close();
        network.shutdownNow();
        if (map != null) map.close();
        if (layers != null) layers.close();
        files.shutdownNow();
    }
}
