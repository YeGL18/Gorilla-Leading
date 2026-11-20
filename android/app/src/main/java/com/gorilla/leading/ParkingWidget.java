package com.gorilla.leading;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.SystemClock;
import android.view.View;
import android.widget.RemoteViews;

public final class ParkingWidget extends AppWidgetProvider {
    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        refresh(context, manager, ids);
    }

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, ParkingWidget.class));
        if (ids.length != 0) refresh(context, manager, ids);
    }

    private static void refresh(Context context, AppWidgetManager manager, int[] ids) {
        ParkingMemory memory = ParkingMemory.shared(context);
        ParkingMemory.Entry entry = memory.active();
        SwiftStrings labels = new SwiftStrings(context, memory.snapshot().language());
        String title = entry != null ? labels.translate("已泊車", "Parked")
            : DrivingService.running() ? labels.translate("駕駛狀態", "Driving status") : "Gorilla Leading";
        RemoteViews view = new RemoteViews(context.getPackageName(), R.layout.parking_widget);
        view.setTextViewText(R.id.parking_widget_title, title);
        view.setTextViewText(R.id.parking_widget_detail, entry != null
            ? entry.floor() : DrivingService.running() ? DrivingService.currentStatus() : labels.translate("開啟主頁", "Open map"));
        view.setViewVisibility(R.id.parking_widget_time, entry == null ? View.GONE : View.VISIBLE);
        if (entry != null) {
            long base = SystemClock.elapsedRealtime() - Math.max(0, System.currentTimeMillis() - entry.parkedAt());
            view.setChronometer(R.id.parking_widget_time, base, "%s", true);
        }
        Intent open = new Intent(context, MainActivity.class)
            .setAction(entry == null ? "com.gorilla.leading.OPEN_MAP" : DrivingService.OPEN_PARKING)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        view.setOnClickPendingIntent(R.id.parking_widget_root,
            PendingIntent.getActivity(context, 48, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        manager.updateAppWidget(ids, view);
    }
}
