package com.gorilla.leading;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public final class ParkingReminder extends BroadcastReceiver {
    private static final String CHANNEL = "parking_timer_reminders";

    static void schedule(Context context, ParkingMemory.Entry entry, boolean english) {
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        Intent update = new Intent(context, ParkingReminder.class);
        PendingIntent existing = PendingIntent.getBroadcast(context, 43, update, PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
        boolean enabled = JourneyStore.get(context).options().getBoolean("parkingReminders", true);
        if (entry == null || !enabled || longStay(context, entry)) {
            if (existing != null) { alarms.cancel(existing); existing.cancel(); }
            context.getSystemService(NotificationManager.class).cancel(44);
            return;
        }
        long now = System.currentTimeMillis();
        for (int minute = 25; minute <= 175; minute += 30) {
            long at = entry.parkedAt() + minute * 60_000L;
            if (at <= now + 10_000) continue;
            PendingIntent intent = PendingIntent.getBroadcast(context, 43, update
                .putExtra("id", entry.id()).putExtra("english", english).putExtra("minute", minute),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent);
            return;
        }
    }

    private static boolean longStay(Context context, ParkingMemory.Entry entry) {
        return ParkingMemory.shared(context).snapshot().entries().stream()
            .filter(other -> !other.active() && other.parkedAt() < entry.parkedAt()
                && JourneyStore.meters(entry.point(), other.point()) <= 100)
            .limit(5).mapToLong(other -> other.departedAt() - other.parkedAt()).average().orElse(0) >= 12_600_000;
    }

    @Override public void onReceive(Context context, Intent intent) {
        ParkingMemory.Entry parked = ParkingMemory.shared(context).active();
        if (parked == null || !parked.id().equals(intent.getStringExtra("id"))
                || !JourneyStore.get(context).options().getBoolean("parkingReminders", true)) return;
        boolean english = intent.getBooleanExtra("english", false);
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL, "Parking timer / 泊車計時", NotificationManager.IMPORTANCE_DEFAULT));
        if (manager.areNotificationsEnabled()) {
            long minutes = Math.max(0, (System.currentTimeMillis() - parked.parkedAt()) / 60_000);
            Intent open = new Intent(context, MainActivity.class).setAction(DrivingService.OPEN_PARKING);
            PendingIntent link = PendingIntent.getActivity(context, 44, open, PendingIntent.FLAG_IMMUTABLE);
            manager.notify(44, new Notification.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(english ? "Parking timer" : "泊車計時")
                .setContentText(english ? "Parked for " + minutes + " min" : "已泊車 " + minutes + " 分鐘")
                .setContentIntent(link).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE).build());
        }
        schedule(context, parked, english);
    }
}
