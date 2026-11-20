package com.gorilla.leading;

import android.content.Context;
import android.content.SharedPreferences;
import android.location.Location;
import android.media.AudioAttributes;
import android.media.SoundPool;
import android.view.HapticFeedbackConstants;
import android.view.View;

final class DriveEffects implements AutoCloseable {
    private final Context context;
    private final SharedPreferences settings;
    private SoundPool sounds;
    private int movingSound, stoppedSound;
    private long movingSince, stationarySince;
    private boolean moving;

    DriveEffects(Context context, SharedPreferences settings) {
        this.context = context;
        this.settings = settings;
    }

    void fix(Location location) {
        if (!settings.getBoolean("effects", false) || !location.hasSpeed()) return;
        if (sounds == null) load();
        long now = location.getElapsedRealtimeMillis();
        if (location.getSpeed() >= 3.3f) {
            stationarySince = 0;
            if (movingSince == 0) movingSince = now;
            if (!moving && now - movingSince >= 3000) {
                moving = true;
                play(movingSound);
            }
        } else if (location.getSpeed() < 1.2f) {
            movingSince = 0;
            if (stationarySince == 0) stationarySince = now;
            if (moving && now - stationarySince >= 12_000) {
                moving = false;
                play(stoppedSound);
            }
        }
    }

    private void load() {
        sounds = new SoundPool.Builder().setMaxStreams(1)
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build();
        movingSound = load("sfx_enter_driving_v2.mp3");
        stoppedSound = load("sfx_enter_stationary_v2.mp3");
    }

    private int load(String name) {
        try (var file = context.getAssets().openFd("Audio/SFX/" + name)) {
            return sounds.load(file, 1);
        } catch (java.io.IOException error) { return 0; }
    }

    private void play(int sound) { if (sounds != null && sound != 0) sounds.play(sound, .65f, .65f, 1, 0, 1); }

    void haptic(View view) {
        if (view != null && settings.getBoolean("haptics", true)) view.performHapticFeedback(HapticFeedbackConstants.CONFIRM);
    }

    void pause() { if (sounds != null) sounds.autoPause(); }

    @Override public void close() {
        if (sounds != null) sounds.release();
        sounds = null;
    }
}
