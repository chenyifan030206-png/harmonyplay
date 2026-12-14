package com.chenyifan.harmonyplay.probe;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.media.MediaRecorder;
import android.os.SystemClock;
import java.util.Arrays;
import static com.chenyifan.harmonyplay.probe.Report.Value.*;

final class AudioProbe {
    private static final int RATE = 44100, PCM = AudioFormat.ENCODING_PCM_16BIT;
    private AudioProbe() {}

    static Report.Value mic() {
        AudioRecord record = null;
        short[] scratch = new short[1024];
        try {
            int min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, PCM);
            if (min <= 0) return UNAVAILABLE;
            record = new AudioRecord(MediaRecorder.AudioSource.MIC, RATE,
                    AudioFormat.CHANNEL_IN_MONO, PCM, Math.max(min, 8192));
            if (record.getState() != AudioRecord.STATE_INITIALIZED) return UNAVAILABLE;
            if (Thread.currentThread().isInterrupted()) return INTERRUPTED;
            record.startRecording();
            int total = 0;
            boolean nonZero = false;
            long end = SystemClock.elapsedRealtime() + 700;
            while (SystemClock.elapsedRealtime() < end) {
                if (Thread.currentThread().isInterrupted()) return INTERRUPTED;
                int n = record.read(scratch, 0, scratch.length, AudioRecord.READ_NON_BLOCKING);
                if (n < 0) return FAILED;
                total += n;
                for (int i = 0; i < n; i++) nonZero |= scratch[i] != 0;
                Arrays.fill(scratch, (short) 0);
                if (total >= RATE/3) break;
                if (n == 0) Thread.sleep(10);
            }
            return total < RATE/10 ? FAILED : nonZero ? HAS_SAMPLES : SILENT;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return INTERRUPTED;
        } catch (SecurityException denied) { return DENIED; }
        catch (RuntimeException unavailable) { return FAILED; }
        finally {
            Arrays.fill(scratch, (short) 0);
            if (record != null) {
                try { record.stop(); } catch (RuntimeException ignored) {}
                try { record.release(); } catch (RuntimeException ignored) {}
            }
        }
    }

    static Report.Value tone() {
        AudioTrack track = null;
        try {
            short[] data = new short[RATE / 4];
            for (int i = 0; i < data.length; i++) {
                double gain = Math.min(1d, Math.min(i, data.length - i) / 400d);
                data[i] = (short) (gain * 1100 * Math.sin(2 * Math.PI * 440 * i / RATE));
            }
            track = new AudioTrack.Builder()
                .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                .setAudioFormat(new AudioFormat.Builder().setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .setSampleRate(RATE).setEncoding(PCM).build())
                .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(data.length * 2).build();
            if (track.write(data, 0, data.length) != data.length) return FAILED;
            if (Thread.currentThread().isInterrupted()) return INTERRUPTED;
            track.play();
            long end = SystemClock.elapsedRealtime() + 900;
            while (SystemClock.elapsedRealtime() < end) {
                if (Thread.currentThread().isInterrupted()) return INTERRUPTED;
                if (track.getPlaybackHeadPosition() >= data.length / 2) return PASS;
                Thread.sleep(15);
            }
            return FAILED;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return INTERRUPTED;
        } catch (SecurityException denied) { return DENIED; }
        catch (RuntimeException unavailable) { return FAILED; }
        finally {
            if (track != null) {
                try { track.stop(); } catch (RuntimeException ignored) {}
                try { track.release(); } catch (RuntimeException ignored) {}
            }
        }
    }
}
