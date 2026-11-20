package com.gorilla.leading;

import android.content.Context;
import android.content.ContextWrapper;
import android.graphics.Bitmap;
import android.util.Base64;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public final class ParkingMemoryTest {
    @Test public void exportRestoresActiveParkingFloorPhotoAndPreferences() throws Exception {
        Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        File folder = Files.createTempDirectory(app.getCacheDir().toPath(), "memory-test-").toFile();
        Context sandbox = new ContextWrapper(app) {
            @Override public File getNoBackupFilesDir() { return folder; }
        };
        try {
            ParkingMemory memory = new ParkingMemory(sandbox);
            ParkingMemory.Entry first = memory.park(new ParkingMemory.Point(22.303, 114.172), "紅磡", "G", "A17");
            ParkingMemory.Entry next = memory.park(new ParkingMemory.Point(22.318, 114.165), "旺角", "B2", "216");
            ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
            Bitmap image = Bitmap.createBitmap(5, 5, Bitmap.Config.ARGB_8888);
            assertTrue(image.compress(Bitmap.CompressFormat.JPEG, 85, jpeg));
            image.recycle();
            memory.update(next.withPhotos(List.of(Base64.encodeToString(jpeg.toByteArray(), Base64.NO_WRAP))));
            memory.preferences("dark", "yue");
            ParkingMemory.Snapshot expected = memory.snapshot();
            assertFalse(memory.find(first.id()).active());
            byte[] backup = ParkingMemory.exportBackup(expected);
            memory.remove(next.id());

            JSONObject broken = new JSONObject(new String(backup, StandardCharsets.UTF_8));
            broken.put("sha256", "");
            try {
                ParkingMemory.importBackup(new ByteArrayInputStream(broken.toString().getBytes(StandardCharsets.UTF_8)));
                fail("A damaged backup passed validation");
            } catch (IOException expectedError) {
                assertEquals(1, new ParkingMemory(sandbox).snapshot().entries().size());
            }
            memory.restore(ParkingMemory.importBackup(new ByteArrayInputStream(backup)));
            ParkingMemory reopened = new ParkingMemory(sandbox);
            assertEquals(expected, reopened.snapshot());
            assertEquals("B2", reopened.active().floor());
            assertEquals(1, reopened.active().photos().size());
        } finally {
            File[] files = folder.listFiles();
            if (files != null) for (File file : files) assertTrue(file.delete());
            assertTrue(folder.delete());
        }
    }
}
