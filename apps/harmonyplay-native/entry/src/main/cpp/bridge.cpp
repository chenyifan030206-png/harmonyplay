#include "lease.h"
#include <array>
#include <cstring>
#include <napi/native_api.h>
extern "C" bool hp_begin(uint32_t);
extern "C" void hp_end(uint32_t);
extern "C" int hp_ingest(uint32_t, const uint8_t *, size_t, uint8_t *, size_t);

namespace {
napi_value Fail(napi_env e) {
    napi_throw_error(e, nullptr, "IAP2_INVALID_FRAME");
    return nullptr;
}
napi_value Link(napi_env e, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2], value;
    void *op = nullptr;
    uint32_t gen;
    if (napi_get_cb_info(e, info, &argc, args, nullptr, &op) != napi_ok || !argc ||
        napi_get_value_uint32(e, args[0], &gen) != napi_ok || !gen)
        return Fail(e);
    switch (reinterpret_cast<uintptr_t>(op)) {
    case 1:
        napi_get_boolean(e, hp_begin(gen), &value);
        return value;
    case 2:
        hp_end(gen);
        napi_get_undefined(e, &value);
        return value;
    }
    void *input, *dest;
    size_t len;
    if (argc != 2 || napi_get_arraybuffer_info(e, args[1], &input, &len) != napi_ok)
        return Fail(e);
    std::array<uint8_t, 65536> response;
    int n = hp_ingest(gen, static_cast<uint8_t *>(input), len, response.data(), response.size());
    if (n < 1 || static_cast<size_t>(n) > response.size() ||
        napi_create_arraybuffer(e, n, &dest, &value) != napi_ok)
        return Fail(e);
    memcpy(dest, response.data(), n);
    return value;
}
struct Job {
    napi_async_work task{};
    napi_deferred deferred{};
    int net = 0, result = -1;
};
napi_value Inspect(napi_env e, napi_callback_info info) {
    napi_value arg, name, promise;
    size_t count = 1;
    auto j = new Job;
    if (napi_get_cb_info(e, info, &count, &arg, nullptr, nullptr) != napi_ok || count != 1 ||
        napi_get_value_int32(e, arg, &j->net) != napi_ok ||
        napi_create_promise(e, &j->deferred, &promise) != napi_ok) {
        delete j;
        return Fail(e);
    }
    napi_create_string_utf8(e, "inspectWifi", NAPI_AUTO_LENGTH, &name);
    auto run = [](napi_env, void *ctx) {
        auto job = static_cast<Job *>(ctx);
        job->result = hp::inspectWifi(job->net);
    };
    auto done = [](napi_env env, napi_status status, void *ctx) {
        auto job = static_cast<Job *>(ctx);
        napi_value result;
        napi_create_int32(env, status == napi_ok ? job->result : -1, &result);
        napi_resolve_deferred(env, job->deferred, result);
        if (job->task)
            napi_delete_async_work(env, job->task);
        delete job;
    };
    if (napi_create_async_work(e, nullptr, name, run, done, j, &j->task) != napi_ok ||
        napi_queue_async_work(e, j->task) != napi_ok)
        done(e, napi_generic_failure, j);
    return promise;
}
napi_value Init(napi_env e, napi_value exports) {
    napi_property_descriptor methods[] = {
        {"begin", nullptr, Link, nullptr, nullptr, nullptr, napi_default, reinterpret_cast<void *>(1)},
        {"end", nullptr, Link, nullptr, nullptr, nullptr, napi_default, reinterpret_cast<void *>(2)},
        {"ingest", nullptr, Link, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"inspectWifi", nullptr, Inspect, nullptr, nullptr, nullptr, napi_default, nullptr}};
    return napi_define_properties(e, exports, 4, methods) == napi_ok ? exports : nullptr;
}
napi_module module{1, 0, nullptr, Init, "harmonyplay", nullptr, {nullptr}};
} // namespace
extern "C" __attribute__((constructor)) void RegisterHarmonyPlay() { napi_module_register(&module); }
