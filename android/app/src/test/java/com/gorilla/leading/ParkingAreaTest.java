package com.gorilla.leading;

import org.junit.Test;

import java.util.List;
import java.util.UUID;

import static org.junit.Assert.*;

public final class ParkingAreaTest {
    @Test public void validatesPolygonsAndLearnsNearbyRecords() {
        var a = point(0, 0);
        var b = point(0, 1);
        var c = point(1, 1);
        var d = point(1, 0);
        var boundary = List.of(a, b, c, d);
        assertTrue(ParkingArea.valid(boundary));
        assertFalse(ParkingArea.valid(List.of(a, c, b, d)));
        assertFalse(ParkingArea.valid(List.of(a, a, c)));
        assertTrue(ParkingArea.contains(boundary, point(.5, .5)));
        assertTrue(ParkingArea.contains(boundary, a));
        assertFalse(ParkingArea.contains(boundary, point(-.5, .5)));

        var first = entry(a, 1);
        var near = entry(point(.1, .1), 2);
        List<ParkingArea> learned = ParkingArea.reconcile(List.of(), List.of(near, first));
        assertEquals(1, learned.size());
        assertEquals(2, learned.get(0).members().size());
        assertTrue(learned.get(0).radius() > 25);
    }

    @Test public void newParkingRespectsDrawnBoundaryBeforeDistance() {
        var first = entry(point(.5, .5), 1);
        var lot = ParkingArea.reconcile(List.of(), List.of(first)).get(0).edit("Named lot",
            List.of(point(0, 0), point(0, 1), point(1, 1), point(1, 0)));
        var inside = entry(point(.2, .6), 2);
        var justOutside = entry(point(-.01, .5), 3);
        var groups = ParkingArea.reconcile(List.of(lot), List.of(justOutside, inside, first));
        assertEquals(2, groups.size());
        assertTrue(groups.get(0).members().contains(inside.id()));
        assertFalse(groups.get(0).members().contains(justOutside.id()));
    }

    @Test public void estimatesFloorsFromConfirmedSamplesAtSameReference() {
        ParkingMemory.Entry first = new ParkingMemory.Entry(UUID.randomUUID().toString(), point(0, 0), "", "2F", "",
            1, 2, List.of(), new ParkingFloorLearning.Sample(0, 9.0, 2));
        ParkingMemory.Entry second = new ParkingMemory.Entry(UUID.randomUUID().toString(), point(0, 0), "", "2F", "",
            2, 3, List.of(), new ParkingFloorLearning.Sample(0, 8.8, 2));
        var next = new ParkingFloorLearning.Sample(0, 9.1, null);
        assertEquals(2, ParkingFloorLearning.estimate(next, List.of(first, second)));
        assertEquals(3, ParkingFloorLearning.estimate(next, List.of(first)));
        assertEquals(-1, ParkingFloorLearning.estimate(new ParkingFloorLearning.Sample(0, -1.5, null), List.of()));
    }

    private static ParkingMemory.Point point(double north, double east) {
        return new ParkingMemory.Point(22.31 + north * .001, 114.17 + east * .001);
    }

    private static ParkingMemory.Entry entry(ParkingMemory.Point point, long time) {
        return new ParkingMemory.Entry(UUID.randomUUID().toString(), point, "Test parking lot", "", "", time, time + 1, List.of());
    }
}
