// The EGL context and the codec are created, used and destroyed on the session worker.
#include "media.h"
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <algorithm>
#include <chrono>
#include <ctime>
#include <memory>

namespace {
using Clock = std::chrono::steady_clock;
class Dashboard {
    EGLDisplay display = EGL_NO_DISPLAY;
    EGLSurface surface = EGL_NO_SURFACE;
    EGLContext context = EGL_NO_CONTEXT;
    int width = 0, height = 0;
    Clock::time_point next{};
    int period = 0;
    void rect(int x, int y, int w, int h, int rgb) {
        glScissor(x * width / 1000, height - (y + h) * height / 1000,
                  (x + w) * width / 1000 - x * width / 1000, (y + h) * height / 1000 - y * height / 1000);
        glClearColor(((rgb >> 16) & 255) / 255.f, ((rgb >> 8) & 255) / 255.f, (rgb & 255) / 255.f, 1);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    void digit(int x, int value) {
        constexpr unsigned mask[] = {63, 6, 91, 79, 102, 109, 125, 7, 127, 111};
        constexpr int bars[][4] = {{0, 0, 46, 14}, {39, 0, 7, 80}, {39, 80, 7, 80}, {0, 146, 46, 14},
                                   {0, 80, 7, 80}, {0, 0, 7, 80},  {0, 73, 46, 14}};
        for (int i = 0; i < 7; ++i)
            if (mask[value] & (1 << i))
                rect(x + bars[i][0], 85 + bars[i][1], bars[i][2], bars[i][3], 0xD2EDE7);
    }

  public:
    bool attach(OHNativeWindow *window, int w, int h, int fps) {
        width = w;
        height = h;
        period = 1000 / std::min(fps, 15);
        display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (display == EGL_NO_DISPLAY || !eglInitialize(display, nullptr, nullptr) ||
            !eglBindAPI(EGL_OPENGL_ES_API))
            return false;
        EGLint attrs[] = {EGL_SURFACE_TYPE,
                          EGL_WINDOW_BIT,
                          EGL_RENDERABLE_TYPE,
                          EGL_OPENGL_ES2_BIT,
                          EGL_RED_SIZE,
                          8,
                          EGL_GREEN_SIZE,
                          8,
                          EGL_BLUE_SIZE,
                          8,
                          EGL_ALPHA_SIZE,
                          8,
                          EGL_NONE};
        EGLConfig cfg{};
        EGLint n = 0;
        if (!eglChooseConfig(display, attrs, &cfg, 1, &n) || n != 1)
            return false;
        EGLint options[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
        context = eglCreateContext(display, cfg, EGL_NO_CONTEXT, options);
        if (context == EGL_NO_CONTEXT)
            return false;
        surface =
            eglCreateWindowSurface(display, cfg, reinterpret_cast<EGLNativeWindowType>(window), nullptr);
        if (surface == EGL_NO_SURFACE || !eglMakeCurrent(display, surface, surface, context))
            return false;
        glEnable(GL_SCISSOR_TEST);
        return true;
    }
    bool draw(unsigned focus, unsigned player) {
        auto now = Clock::now();
        if (now < next)
            return true;
        next = now + std::chrono::milliseconds(period);
        time_t sec = time(nullptr);
        tm actual{};
        if (!localtime_r(&sec, &actual))
            return false;
        rect(0, 0, 1000, 1000, 0x0B1923);
        digit(55, actual.tm_hour / 10);
        digit(118, actual.tm_hour % 10);
        rect(180, 123, 8, 16, 0x66D6B5);
        rect(180, 192, 8, 16, 0x66D6B5);
        digit(205, actual.tm_min / 10);
        digit(268, actual.tm_min % 10);
        rect(365, 157, 585, 8, 0x274452);
        for (int i = 0; i < 2; ++i) {
            int x = 50 + i * 480;
            rect(x, 350, 420, 550, focus == i ? 0x7CE5BF : 0x294453);
            rect(x + 5, 360, 410, 530, focus == i ? 0x175551 : 0x192F3A);
        }
        const int ink = player ? 0xEDFAFF : 0x74959D;
        if (player == 2) {
            rect(207, 510, 36, 230, ink);
            rect(277, 510, 36, 230, ink);
        } else
            for (int i = 0; i < 60; ++i)
                rect(213 + i * 2, 505 + i * 2, 2, 240 - i * 4, ink);
        rect(686, 522, 108, 206, ink);
        return glGetError() == GL_NO_ERROR && eglSwapBuffers(display, surface);
    }
    ~Dashboard() {
        if (display == EGL_NO_DISPLAY)
            return;
        eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (surface != EGL_NO_SURFACE)
            eglDestroySurface(display, surface);
        if (context != EGL_NO_CONTEXT)
            eglDestroyContext(display, context);
        eglTerminate(display);
        eglReleaseThread();
    }
};
struct Producer {
    uint32_t generation;
    hp::MediaSource source;
    Dashboard dashboard;
    hp::AccessUnit frame{};
    bool mirror;
    Producer(uint32_t g, bool m) : generation(g), source(g), mirror(m) {}
};
struct BorrowedUnit {
    int64_t pts;
    const uint8_t *data;
    size_t length;
    const uint8_t *parameters;
    size_t size;
    bool key;
};
} // namespace
extern "C" Producer *hp_source(uint32_t g, uint32_t w, uint32_t h, uint32_t fps, uint32_t mode) {
    auto p = std::make_unique<Producer>(g, mode & 1);
    if (!p->source.configure(w, h, fps, std::clamp<int64_t>(int64_t(w) * h * fps / 5, 500000, 6000000)))
        return nullptr;
    if (!p->mirror && !p->dashboard.attach(p->source.surface(), w, h, fps))
        return nullptr;
    if (mode && !p->source.startCapture(p->mirror, (mode & 2) != 0))
        return nullptr;
    return p.release();
}
extern "C" bool hp_draw(Producer *p, uint32_t focus, uint32_t player, bool idr) {
    return !p->source.error() && (!idr || p->source.requestKeyFrame()) &&
           (p->mirror || p->dashboard.draw(focus, player));
}
extern "C" int hp_take(Producer *p, bool pcm, BorrowedUnit *out) {
    if (p->source.error())
        return -1;
    auto &u = p->frame;
    if (!p->source.take(p->generation, pcm, u))
        return 0;
    *out = {u.ptsUs, u.bytes.data(), u.bytes.size(), u.parameters.data(), u.parameters.size(), u.key};
    return 1;
}
extern "C" void hp_close_source(Producer *p) { delete p; }
