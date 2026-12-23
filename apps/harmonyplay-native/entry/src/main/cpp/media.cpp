#include "media.h"
#include <algorithm>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcapability.h>
#include <multimedia/player_framework/native_avformat.h>
#include <native_window/external_window.h>

extern "C" bool hp_avcc_matches(const uint8_t *, size_t, uint32_t, uint32_t);
namespace hp {
bool MediaSource::configure(int w, int h, int fps, int64_t bitrate) {
    if (!generation || codec || w < 64 || h < 64 || w > 1280 || h > 720 || ((w | h) & 1) || fps < 1 ||
        fps > 30 || bitrate <= 0 || bitrate > 20000000)
        return false;
    auto cap = OH_AVCodec_GetCapabilityByCategory("video/avc", true, HARDWARE);
    auto name = cap ? OH_AVCapability_GetName(cap) : nullptr;
    if (!name || !(codec = OH_VideoEncoder_CreateByName(name)))
        return false;
    width = w;
    height = h;
    OH_AVCodecCallback callbacks{};
    callbacks.onError = [](OH_AVCodec *, int32_t code, void *p) {
        static_cast<MediaSource *>(p)->fault = code ? code : -1;
    };
    callbacks.onStreamChanged = [](OH_AVCodec *, OH_AVFormat *fmt, void *p) {
        auto &self = *static_cast<MediaSource *>(p);
        int32_t w = 0, h = 0;
        if (OH_AVFormat_GetIntValue(fmt, OH_MD_KEY_WIDTH, &w) &&
            OH_AVFormat_GetIntValue(fmt, OH_MD_KEY_HEIGHT, &h) && (w != self.width || h != self.height))
            self.fault = -2;
    };
    callbacks.onNewOutputBuffer = [](OH_AVCodec *encoder, uint32_t i, OH_AVBuffer *buf, void *p) {
        auto &self = *static_cast<MediaSource *>(p);
        self.receive(buf, false, 0);
        if (OH_VideoEncoder_FreeOutputBuffer(encoder, i) != AV_ERR_OK)
            self.fault = -3;
    };
    auto f = OH_AVFormat_CreateVideoFormat("video/avc", w, h);
    bool ok = f && OH_AVFormat_SetIntValue(f, OH_MD_KEY_PIXEL_FORMAT, AV_PIXEL_FORMAT_SURFACE_FORMAT) &&
              OH_AVFormat_SetDoubleValue(f, OH_MD_KEY_FRAME_RATE, fps) &&
              OH_AVFormat_SetLongValue(f, OH_MD_KEY_BITRATE, bitrate) &&
              OH_AVFormat_SetIntValue(f, OH_MD_KEY_I_FRAME_INTERVAL, 1000) &&
              OH_VideoEncoder_RegisterCallback(codec, callbacks, this) == AV_ERR_OK &&
              OH_VideoEncoder_Configure(codec, f) == AV_ERR_OK &&
              OH_VideoEncoder_GetSurface(codec, &window) == AV_ERR_OK && window &&
              OH_VideoEncoder_Prepare(codec) == AV_ERR_OK;
    if (f)
        OH_AVFormat_Destroy(f);
    enabled = ok;
    if (!ok || OH_VideoEncoder_Start(codec) != AV_ERR_OK) {
        close();
        return false;
    }
    started = true;
    return true;
}

bool MediaSource::startCapture(bool mirror, bool allowPlayback) {
    if (!started || capture || fault)
        return false;
    capture = OH_AVScreenCapture_Create();
    if (!capture)
        return false;
    OH_AVScreenCaptureConfig cfg{};
    cfg.captureMode = OH_CAPTURE_HOME_SCREEN;
    cfg.dataType = OH_ORIGINAL_STREAM;
    if (mirror) {
        auto &videoInfo = cfg.videoInfo.videoCapInfo;
        videoInfo.videoFrameWidth = width;
        videoInfo.videoFrameHeight = height;
        videoInfo.videoSource = OH_VIDEO_SOURCE_SURFACE_RGBA;
    }
    if (allowPlayback)
        cfg.audioInfo.innerCapInfo = {48000, 2, mirror ? OH_ALL_PLAYBACK : OH_APP_PLAYBACK};
    auto state = [](OH_AVScreenCapture *, OH_AVScreenCaptureStateCode s, void *p) {
        auto &self = *static_cast<MediaSource *>(p);
        if (s != OH_SCREEN_CAPTURE_STATE_STARTED) {
            self.enabled = false;
            self.fault = -100 - static_cast<int>(s);
        }
    };
    auto data = [](OH_AVScreenCapture *, OH_AVBuffer *buffer, OH_AVScreenCaptureBufferType type,
                   int64_t stamp, void *p) {
        if (type == OH_SCREEN_CAPTURE_BUFFERTYPE_AUDIO_INNER)
            static_cast<MediaSource *>(p)->receive(buffer, true, stamp);
    };
    auto fail = [](OH_AVScreenCapture *, int32_t code, void *p) {
        static_cast<MediaSource *>(p)->fault = code ? code : -4;
    };
    if (OH_AVScreenCapture_SetStateCallback(capture, state, this) != 0 ||
        OH_AVScreenCapture_SetErrorCallback(capture, fail, this) != 0 ||
        OH_AVScreenCapture_SetDataCallback(capture, data, this) != 0 ||
        OH_AVScreenCapture_SetMicrophoneEnabled(capture, false) != 0 ||
        (mirror &&
         OH_AVScreenCapture_SetPickerMode(capture, OH_CAPTURE_PICKER_MODE_SCREEN_AND_WINDOW) != 0) ||
        OH_AVScreenCapture_Init(capture, cfg) != 0 ||
        (mirror ? OH_AVScreenCapture_StartScreenCaptureWithSurface(capture, window)
                : OH_AVScreenCapture_StartScreenCapture(capture)) != 0) {
        close();
        return false;
    }
    return true;
}

bool MediaSource::requestKeyFrame() {
    if (!started || fault)
        return false;
    auto f = OH_AVFormat_Create();
    if (!f)
        return false;
    bool ok = OH_AVFormat_SetIntValue(f, OH_MD_KEY_REQUEST_I_FRAME, 1) &&
              OH_VideoEncoder_SetParameter(codec, f) == AV_ERR_OK;
    OH_AVFormat_Destroy(f);
    return ok;
}
void MediaSource::receive(OH_AVBuffer *buf, bool pcm, int64_t stamp) {
    if (!enabled || fault || !buf)
        return;
    OH_AVCodecBufferAttr a{};
    auto data = OH_AVBuffer_GetAddr(buf);
    if (!data || OH_AVBuffer_GetBufferAttr(buf, &a) != AV_ERR_OK || a.offset < 0 || a.size <= 0 ||
        a.size > (pcm ? 65536 : 2097152) || a.offset > OH_AVBuffer_GetCapacity(buf) - a.size ||
        (pcm && a.size % 4)) {
        fault = -5;
        return;
    }
    std::lock_guard<std::mutex> guard(lock);
    if (!enabled || fault)
        return;
    data += a.offset;
    bool key = !pcm && (a.flags & AVCODEC_BUFFER_FLAGS_SYNC_FRAME);
    if (!pcm && (a.flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA || key)) {
        // Some encoders coalesce Annex B parameter sets and an IDR.
        // Distinguish a real slice from a configuration-only callback.
        bool sps = false, pps = false, idr = false;
        for (int32_t i = 0; i + 3 < a.size && data[0] != 1; ++i) {
            if (data[i] || data[i + 1] || data[i + 2] != 1)
                continue;
            const auto kind = data[i + 3] & 31;
            sps |= kind == 7;
            pps |= kind == 8;
            idr |= kind == 5;
        }
        if (sps && pps) {
            config.assign(data, data + a.size);
            needKey = true;
            if (!idr)
                return;
            key = true;
        } else if (a.flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) {
            if (data[0] != 1 || !hp_avcc_matches(data, a.size, width, height)) {
                fault = -6;
                return;
            }
            config.assign(data, data + a.size);
            needKey = true;
            return;
        }
    }
    auto &last = pcm ? audioPts : videoPts;
    const int64_t pts = pcm ? stamp / 1000 : a.pts;
    if (pts < 0 || pts <= last)
        return;
    auto &q = pcm ? audio : video;
    if (!pcm) {
        if (key || q.size() >= 4) {
            q.clear();
            needKey = true;
        }
        if (needKey && (!key || config.empty()))
            return;
        needKey = false;
    } else if (q.size() >= 12)
        q.pop_front();
    last = pts;
    q.push_back({pts, key, {data, data + a.size}, key ? config : std::vector<uint8_t>{}});
}
bool MediaSource::take(uint32_t owner, bool pcm, AccessUnit &out) {
    std::lock_guard<std::mutex> guard(lock);
    auto &q = pcm ? audio : video;
    if (owner != generation || fault || !enabled || q.empty())
        return false;
    out = std::move(q.front());
    q.pop_front();
    return true;
}
void MediaSource::close() {
    enabled = false;
    if (capture) {
        OH_AVScreenCapture_StopScreenCapture(capture);
        OH_AVScreenCapture_Release(capture);
        capture = nullptr;
    }
    if (started) {
        OH_VideoEncoder_Stop(codec);
        started = false;
    }
    if (window) {
        OH_NativeWindow_DestroyNativeWindow(window);
        window = nullptr;
    }
    if (codec) {
        OH_VideoEncoder_Destroy(codec);
        codec = nullptr;
    }
    std::lock_guard<std::mutex> guard(lock);
    video.clear();
    audio.clear();
    config.clear();
}
} // namespace hp
