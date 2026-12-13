// SPDX-License-Identifier: GPL-3.0-only
package io.github.hypercar.core;

import java.lang.management.ManagementFactory;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;
import java.util.Random;

final class EncodedPicturePacketHostTest {
    private static final Random RANDOM = new Random(1213);
    private static volatile byte[] result;

    static byte[] baseline(long pts, int x, int y, int w, int h,
                           byte[] config, boolean key, ByteBuffer picture) {
        byte[] data = new byte[picture.remaining()];
        picture.get(data);
        byte[] headers = key ? config : new byte[0];
        return ByteBuffer.allocate(24 + headers.length + data.length).order(ByteOrder.LITTLE_ENDIAN)
                .putLong(pts).putInt(x).putInt(y).putInt(w).putInt(h).put(headers).put(data).array();
    }

    static ByteBuffer backing(boolean direct, int capacity) {
        return direct ? ByteBuffer.allocateDirect(capacity) : ByteBuffer.allocate(capacity);
    }

    static void parity(boolean direct, boolean readOnly, boolean key, int size, int offset, int csd) {
        byte[] config = new byte[csd];
        byte[] source = new byte[offset + size + 13];
        RANDOM.nextBytes(config);
        RANDOM.nextBytes(source);
        ByteBuffer original = backing(direct, source.length);
        original.put(source).position(offset).limit(offset + size);
        if (readOnly) original = original.asReadOnlyBuffer();
        long pts = Long.MIN_VALUE + RANDOM.nextLong(100000000);
        int x = RANDOM.nextInt(2048), y = RANDOM.nextInt(2048), w = 1920, h = 1080;
        ByteBuffer view = original.duplicate();
        byte[] actual = EncodedPicturePacket.pack(pts, x, y, w, h, config, key, view);
        byte[] expected = baseline(pts, x, y, w, h, config, key, original.duplicate());
        if (!Arrays.equals(actual, expected) || view.hasRemaining() || original.position() != offset
                || original.limit() != offset + size) throw new AssertionError("packet mismatch");
        ByteBuffer out = ByteBuffer.wrap(actual).order(ByteOrder.LITTLE_ENDIAN);
        if (out.getLong() != pts || out.getInt() != x || out.getInt() != y || out.getInt() != w || out.getInt() != h
                || actual.length != 24 + size + (key ? csd : 0)) throw new AssertionError("JNI layout mismatch");
        if (!original.isReadOnly()) {
            for (int i = offset; i < offset + size; i++) original.put(i, (byte)0x55);
            if (!Arrays.equals(actual, expected)) throw new AssertionError("retained input");
        }
    }

    static long allocated(com.sun.management.ThreadMXBean mx, boolean improved, ByteBuffer source,
                          byte[] config, int frames) {
        long thread = Thread.currentThread().getId();
        long before = mx.getThreadAllocatedBytes(thread);
        for (int i = 0; i < frames; i++) {
            ByteBuffer view = source.duplicate();
            result = improved
                    ? EncodedPicturePacket.pack(i, 0, 0, 1280, 720, config, i % 60 == 0, view)
                    : baseline(i, 0, 0, 1280, 720, config, i % 60 == 0, view);
        }
        return mx.getThreadAllocatedBytes(thread) - before;
    }

    public static void main(String[] args) {
        int tests = 0;
        for (boolean direct : new boolean[]{false, true})
            for (boolean readOnly : new boolean[]{false, true})
                for (boolean key : new boolean[]{false, true})
                    for (int size : new int[]{0, 1, 7, 16000, 65536, 1048576, 8388608})
                        for (int offset : new int[]{0, 3, 32})
                            for (int csd : new int[]{0, 29, 175}) {
                                parity(direct, readOnly, key, size, offset, csd);
                                tests++;
                            }
        System.out.println("packet parity and ownership: " + tests + " cases PASS");
        com.sun.management.ThreadMXBean mx = (com.sun.management.ThreadMXBean) ManagementFactory.getThreadMXBean();
        if (!mx.isThreadAllocatedMemorySupported()) throw new IllegalStateException("allocation metrics unavailable");
        mx.setThreadAllocatedMemoryEnabled(true);
        for (int size : new int[]{8192, 32768, 131072}) {
            ByteBuffer source = ByteBuffer.allocateDirect(size);
            byte[] config = new byte[64];
            allocated(mx, false, source, config, 600);
            allocated(mx, true, source, config, 600);
            long old = allocated(mx, false, source, config, 1500);
            long now = allocated(mx, true, source, config, 1500);
            if (old - now < 1500L * (size - 64L)) throw new AssertionError("expected one copy saved");
            System.out.printf(java.util.Locale.ROOT, "%d B/frame | before %d B | after %d B | %.2f%% fewer bytes allocated%n",
                    size, old, now, 100.0 * (old - now) / old);
        }
    }
}
