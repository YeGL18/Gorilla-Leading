package com.gorilla.leading;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;

import org.junit.Test;
import static org.junit.Assert.*;

public class AcTelemetryTest {
    @Test public void decodesAssettoCorsaLittleEndianPackets() {
        byte[] packet = new byte[328];
        ByteBuffer values = ByteBuffer.wrap(packet).order(ByteOrder.LITTLE_ENDIAN);
        packet[0] = 97;
        values.putInt(4, 328).putFloat(8, 123).putFloat(68, 6415).putInt(76, 5);
        values.putFloat(32, .28f).putFloat(36, .17f).putInt(40, 102123).putInt(52, 3);
        values.putFloat(56, .57f).putFloat(60, .04f);
        AcTelemetry.Sample sample = AcTelemetry.sample(packet, packet.length);
        assertNotNull(sample);
        assertEquals("4", sample.gearName());
        assertEquals(123, sample.speed(), 0);
        assertEquals("1:42.123", AcTelemetry.lapTime(sample.current()));
        assertEquals(.28, sample.lateral(), .001);
        values.putFloat(8, Float.NaN);
        assertNull(AcTelemetry.sample(packet, packet.length));

        byte[] namePacket = new byte[408];
        byte[] car = "Gorilla 測試 GT".getBytes(StandardCharsets.UTF_16LE);
        System.arraycopy(car, 0, namePacket, 0, car.length);
        ByteBuffer.wrap(namePacket).order(ByteOrder.LITTLE_ENDIAN).putInt(200, 4242).putInt(204, 1);
        assertEquals("Gorilla 測試 GT", AcTelemetry.names(namePacket, namePacket.length).car());
        assertArrayEquals(new byte[]{0, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0}, AcTelemetry.command(3));
    }
}
