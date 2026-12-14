package com.chenyifan.harmonyplay.probe;

import android.media.Image;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaFormat;
import android.os.Build;
import android.os.SystemClock;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.List;
import static com.chenyifan.harmonyplay.probe.Report.Value.*;

/** Test only locally generated YUV frames. No screen capture and no network output. */
final class AvcProbe {
    private static final int W = 320, H = 240;
    private static final String AVC_TYPE = MediaFormat.MIMETYPE_VIDEO_AVC;
    private static final int FLEX = MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible;
    private static final int[] Y = {235, 210, 170, 145, 106, 81, 41, 16};
    private static final int[] U = {128, 16, 166, 54, 202, 90, 240, 128};
    private static final int[] V = {128, 146, 16, 34, 222, 240, 110, 128};

    final Report.Value hardware, output;

    private AvcProbe(Report.Value hardware, Report.Value output) {
        this.hardware = hardware;
        this.output = output;
    }

    static AvcProbe run() {
        final boolean canClassify = Build.VERSION.SDK_INT >= 29;
        final List<String> hardware = new ArrayList<>(), others = new ArrayList<>();
        boolean foundHardware = false, foundAvc = false, errors = false;
        try {
            for (MediaCodecInfo info : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (!info.isEncoder()) continue;
                for (String type : info.getSupportedTypes()) {
                    if (!AVC_TYPE.equalsIgnoreCase(type)) continue;
                    foundAvc = true;
                    boolean hw = canClassify && info.isHardwareAccelerated();
                    if (hw) foundHardware = true;
                    try {
                        MediaCodecInfo.CodecCapabilities caps = info.getCapabilitiesForType(type);
                        if (!caps.getVideoCapabilities().areSizeAndRateSupported(W, H, 15)) continue;
                        for (int format : caps.colorFormats) {
                            if (format == FLEX) {
                                (hw ? hardware : others).add(info.getName());
                                break;
                            }
                        }
                    } catch (RuntimeException e) { errors = true; }
                }
            }
        } catch (RuntimeException | LinkageError e) { return new AvcProbe(UNKNOWN, FAILED); }

        Report.Value hwResult = !canClassify ? UNCLASSIFIED : !hardware.isEmpty() ? FAILED
                : errors ? UNKNOWN : foundHardware ? UNSUITABLE : NOT_REPORTED;
        for (int i = 0; i < Math.min(2, hardware.size()); ++i) {
            if (tryEncode(hardware.get(i))) return new AvcProbe(PASS, HW);
        }
        if (!others.isEmpty() && tryEncode(others.get(0))) {
            return new AvcProbe(hwResult, canClassify ? SW : AVC);
        }
        return new AvcProbe(hwResult, errors || !hardware.isEmpty() || !others.isEmpty() ? FAILED
                : foundAvc ? UNSUITABLE : UNAVAILABLE);
    }

    private static boolean tryEncode(String name) {
        if (Thread.currentThread().isInterrupted()) return false;
        MediaCodec codec = null;
        try {
            MediaFormat fmt = MediaFormat.createVideoFormat(AVC_TYPE, W, H);
            fmt.setInteger(MediaFormat.KEY_COLOR_FORMAT, FLEX);
            fmt.setInteger(MediaFormat.KEY_BIT_RATE, 400_000);
            fmt.setInteger(MediaFormat.KEY_FRAME_RATE, 15);
            fmt.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
            codec = MediaCodec.createByCodecName(name);
            codec.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            codec.start();
            MediaCodec.BufferInfo sample = new MediaCodec.BufferInfo();
            int queued = 0;
            long deadline = SystemClock.elapsedRealtime() + 2000;
            while (SystemClock.elapsedRealtime() < deadline && !Thread.currentThread().isInterrupted()) {
                int input = queued < 5 ? codec.dequeueInputBuffer(15_000) : -1;
                if (input >= 0) {
                    if (queued < 4) {
                        Image image = codec.getInputImage(input);
                        if (image == null) return false;
                        Image.Plane[] planes = image.getPlanes();
                        fill(planes[0], W, H, Y);
                        fill(planes[1], W/2, H/2, U);
                        fill(planes[2], W/2, H/2, V);
                        // queueInputBuffer transfers ownership of the image to the codec.
                        codec.queueInputBuffer(input, 0, W*H*3/2, queued*66667L, 0);
                    } else {
                        codec.queueInputBuffer(input, 0, 0, queued*66667L, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                    }
                    ++queued;
                }
                int output = codec.dequeueOutputBuffer(sample, 15_000);
                if (output < 0) continue;
                boolean data = queued > 0 && sample.size > 0
                        && (sample.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0;
                codec.releaseOutputBuffer(output, false);
                if (data) return true;
                if ((sample.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
            }
        } catch (Exception | LinkageError ignored) {
            // Deliberately don't collect codec names, stack traces or device-specific messages.
        } finally {
            if (codec != null) {
                try { codec.stop(); } catch (RuntimeException ignored) {}
                try { codec.release(); } catch (RuntimeException ignored) {}
            }
        }
        return false;
    }

    private static void fill(Image.Plane p, int w, int h, int[] components) {
        ByteBuffer b = p.getBuffer();
        int stride = p.getRowStride(), pixel = p.getPixelStride();
        for (int y = 0; y < h; y++) {
            int base = b.position() + y * stride;
            for (int x = 0; x < w; x++) b.put(base + x * pixel, (byte) components[x * 8 / w]);
        }
    }
}
