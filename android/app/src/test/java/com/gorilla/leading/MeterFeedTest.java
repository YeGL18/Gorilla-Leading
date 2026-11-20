package com.gorilla.leading;

import org.junit.Test;

import static org.junit.Assert.*;

public class MeterFeedTest {
    @Test public void findsPositionHeaderAndDecodesQuotedStreetAndRates() throws Exception {
        String csv = "\ufeff2026-11-11\r\n,,,,,,,,,,\r\n"
            + "PoleId,ParkingSpaceId,Latitude,Longitude,VehicleType,Street,Street_tc,LPP,OperatingPeriod,TimeUnit,PaymentUnit\r\n"
            + "1,1A,22.2459056,114.1862428,A,\"ISLAND ROAD, WEST\",香島道,30,D,15,4.00\r\n"
            + "91001,91001A,22.25,114.18,A,TEST,,30,D,15,4.00\r\n"
            + "2,2A,90,114.18,G,OUTSIDE,,30,D,15,4.00";
        var parsed = MeterFeed.locations(csv);
        assertEquals(1, parsed.size());
        var space = parsed.get(0);
        assertEquals("1A", space.id());
        assertEquals("ISLAND ROAD, WEST", space.english());
        assertEquals("香島道", space.chinese());
        assertEquals(4, space.fee(), 0);
        assertTrue(MeterFeed.Vehicle.PRIVATE.accepts(space.bayType()));
        assertFalse(MeterFeed.Vehicle.HEAVY.accepts(space.bayType()));
    }

    @Test public void retainsProviderOperationAndOccupancyAsSeparateValues() throws Exception {
        String csv = "ParkingSpaceId,ParkingMeterStatus,OccupancyStatus,OccupancyDateChanged\r\n"
            + "1A,N,V,11/11/2026 11:05:53 PM\r\n2A,S,O,11/11/2026 11:17:41 PM\r\n";
        var snapshot = MeterFeed.statuses(csv);
        assertTrue(snapshot.get("1A").operating());
        assertEquals("V", snapshot.get("1A").occupancy());
        assertFalse(snapshot.get("2A").operating());
        assertEquals("O", snapshot.get("2A").occupancy());
    }
}
