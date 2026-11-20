package com.gorilla.leading;

import org.junit.Test;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

public class GpsSpeedFilterTest {
    @Test public void filtersAJumpAndRestartsAfterLossOfGps() {
        var filter = new GpsSpeedFilter();
        assertEquals(30, filter.update(30, 1000), .01);
        assertEquals(30, filter.update(30, 2000), .01);
        double noisyReading = filter.update(45, 3000);
        assertTrue(noisyReading > 30 && noisyReading < 45);
        assertEquals(noisyReading, filter.update(120, 3000), .01);
        assertEquals(10, filter.update(10, 14_000), .01);
        filter.reset();
        assertEquals(0, filter.update(0, 15_000), .01);
    }
}
