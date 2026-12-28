#pragma once
#include <atomic>
#include <deque>
#include <multimedia/player_framework/native_avcodec_videoencoder.h>
#include <multimedia/player_framework/native_avscreen_capture.h>
#include <mutex>
#include <vector>

namespace hp {
struct AccessUnit {
    int64_t ptsUs;
    bool key;
    std::vector<uint8_t> bytes;
    std::vector<uint8_t> parameters;
};
// Internal producer only. No capture operation is exported to JS. The authorized
// session must own one instance per generation and drain it on its media worker.
class MediaSource final {
    std::mutex lock;
    std::atomic<int> fault{0};
    std::atomic<bool> enabled{false};
    OH_AVScreenCapture *capture = nullptr;
    OH_AVCodec *codec = nullptr;
    OHNativeWindow *window = nullptr;
    std::deque<AccessUnit> video, audio;
    std::vector<uint8_t> config;
    const uint32_t generation;
    int width = 0, height = 0;
    int64_t videoPts = -1, audioPts = -1;
    bool needKey = true, started = false;
    void receive(OH_AVBuffer *, bool, int64_t);

  public:
    explicit MediaSource(uint32_t g) : generation(g) {}
    ~MediaSource() { close(); }
    bool configure(int w, int h, int fps, int64_t bitrate);
    OHNativeWindow *surface() const { return window; }
    bool startCapture(bool mirror, bool allowPlayback);
    bool requestKeyFrame();
    int error() const { return fault.load(); }
    bool take(uint32_t owner, bool pcm, AccessUnit &out);
    void close();
};
} // namespace hp
