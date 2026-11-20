package com.gorilla.leading;

import android.content.Context;
import android.content.ContextWrapper;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.nio.file.Files;
import java.util.UUID;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public final class DrivingBackupCompatibilityTest {
    @Test public void convertsSwiftBinaryBackupAndRoundTripsAndroidAndIos() throws Exception {
        var instrumentation = InstrumentationRegistry.getInstrumentation();
        Context app = instrumentation.getTargetContext();
        File folder = Files.createTempDirectory(app.getCacheDir().toPath(), "transfer-test-").toFile();
        Context sandbox = new ContextWrapper(app) {
            @Override public File getNoBackupFilesDir() { return folder; }
        };
        String database = "transfer-test-" + UUID.randomUUID();
        try (JourneyStore journeys = new JourneyStore(app, database, database)) {
            var memory = new ParkingMemory(sandbox);
            DrivingBackup.Payload imported;
            try (var file = instrumentation.getContext().getAssets().open("swift-transfer-fixture.gorillabackup")) {
                imported = DrivingBackup.read(file);
            }
            DrivingBackup.restore(sandbox, imported, memory, journeys);
            assertEquals("Swift Fixture Garage", memory.active().address());
            assertEquals("B2", memory.active().floor());
            assertEquals("S17", memory.active().bay());
            assertEquals(1, memory.active().photos().size());
            assertEquals(2, journeys.archive().trips().size());
            assertEquals("Swift Fixture Visit", journeys.visits().get(0).name());
            assertEquals("Swift Fixture Destination", journeys.places().get(0).name());
            assertNotNull(journeys.predict(new ParkingMemory.Point(22.3181, 114.165), System.currentTimeMillis()));
            assertFalse(DrivingBackup.pending(sandbox));

            var area = memory.areaFor(memory.active().id());
            assertNotNull(area);
            var center = memory.active().point();
            double lat = center.latitude(), lon = center.longitude();
            var boundary = java.util.List.of(new ParkingMemory.Point(lat - .0005, lon - .0005),
                new ParkingMemory.Point(lat + .0005, lon - .0005), new ParkingMemory.Point(lat + .0005, lon + .0005),
                new ParkingMemory.Point(lat - .0005, lon + .0005));
            memory.editArea(area.id(), "Fixture boundary", boundary);
            assertEquals(boundary, new ParkingMemory(sandbox).areaFor(memory.active().id()).boundary());
            byte[] android = DrivingBackup.create(memory, journeys);
            DrivingBackup.Payload restored = DrivingBackup.read(new ByteArrayInputStream(android));
            assertEquals(memory.snapshot(), restored.memory());
            assertEquals(2, restored.archive().trips().size());
            assertEquals(1, restored.archive().visits().size());

            byte[] ios = DrivingBackup.createIos(memory, journeys);
            DrivingBackup.Payload translated = DrivingBackup.read(new ByteArrayInputStream(ios));
            assertEquals(memory.active().address(), translated.memory().entries().get(0).address());
            assertEquals(boundary, translated.memory().areas().get(0).boundary());
            assertEquals(2, translated.archive().trips().size());
            assertEquals(1, translated.memory().entries().get(0).photos().size());
            Files.write(new File(app.getExternalFilesDir(null), "transfer-validation.gorillabackup").toPath(), ios);
        } finally {
            app.deleteDatabase(database);
            app.deleteSharedPreferences(database);
            File[] children = folder.listFiles();
            if (children != null) for (File child : children) child.delete();
            folder.delete();
        }
    }
}
