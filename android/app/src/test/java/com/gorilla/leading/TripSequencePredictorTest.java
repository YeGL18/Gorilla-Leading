package com.gorilla.leading;

import org.junit.Test;

import java.time.Instant;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;

public final class TripSequencePredictorTest {
    private final ZoneId zone = ZoneId.of("Asia/Hong_Kong");
    private final Instant monday = Instant.parse("2026-11-09T01:00:00Z");
    private final ParkingMemory.Point home = new ParkingMemory.Point(22.297, 114.169);
    private final ParkingMemory.Point office = new ParkingMemory.Point(22.334, 114.157);
    private final ParkingMemory.Point gym = new ParkingMemory.Point(22.350, 114.108);
    private final ParkingMemory.Point other = new ParkingMemory.Point(22.279, 114.185);

    @Test public void learnsRepeatedLinkedStopsWithoutJoiningUnrelatedTrips() {
        var legs = new ArrayList<TripSequencePredictor.Leg>();
        for (int day = 0; day < 3; day++) {
            Instant morning = monday.plus(day, ChronoUnit.DAYS);
            legs.add(leg(morning, home, office, "Office"));
            legs.add(leg(morning.plus(7, ChronoUnit.HOURS), office, gym, "Gym"));
            legs.add(leg(morning.plus(10, ChronoUnit.HOURS), other, home, "Home"));
        }
        var prediction = TripSequencePredictor.predict(legs, home, monday.plus(3, ChronoUnit.DAYS).toEpochMilli(), zone);
        assertNotNull(prediction);
        assertEquals("Office", prediction.next().name());
        assertEquals("Gym", prediction.after().name());
        assertEquals(3, prediction.after().count());
    }

    @Test public void doesNotInventASecondStopFromTwoSamplesOrStaleConnections() {
        var legs = new ArrayList<TripSequencePredictor.Leg>();
        for (int day = 0; day < 2; day++) {
            Instant morning = monday.plus(day, ChronoUnit.DAYS);
            legs.add(leg(morning, home, office, "Office"));
            legs.add(leg(morning.plus(7, ChronoUnit.HOURS), office, gym, "Gym"));
        }
        legs.add(leg(monday.plus(2, ChronoUnit.DAYS), home, office, "Office"));
        legs.add(leg(monday.plus(3, ChronoUnit.DAYS), office, gym, "Gym"));
        var prediction = TripSequencePredictor.predict(legs, home, monday.plus(4, ChronoUnit.DAYS).toEpochMilli(), zone);
        assertNotNull(prediction);
        assertEquals("Office", prediction.next().name());
        assertNull(prediction.after());
        assertNull(TripSequencePredictor.predict(List.of(legs.get(0)), home,
            monday.plus(4, ChronoUnit.DAYS).toEpochMilli(), zone));
    }

    private static TripSequencePredictor.Leg leg(Instant time, ParkingMemory.Point from, ParkingMemory.Point to, String name) {
        return new TripSequencePredictor.Leg(time.toEpochMilli(), time.plus(20, ChronoUnit.MINUTES).toEpochMilli(), from, to, name);
    }
}
