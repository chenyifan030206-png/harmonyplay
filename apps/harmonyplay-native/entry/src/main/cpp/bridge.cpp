#include "lease.h"
#include <array>
#include <cstring>
#include <napi/native_api.h>
extern "C" bool hp_begin(uint32_t);
extern "C" void hp_end(uint32_t);
extern "C" int hp_ingest(uint32_t, const uint8_t *, size_t, uint8_t *, size_t);

extern "C" bool hp_auth_start(uint32_t, const char *, const char *, const char *, const char *, const char *);
extern "C" int hp_auth_step(uint32_t, const uint8_t *, size_t, uint8_t *, size_t);
extern "C" bool hp_credentials(uint32_t, const char *, const char *, uint8_t *, size_t);
extern "C" bool hp_run(uint32_t, int, const char *, uint32_t);
extern "C" void hp_cancel(uint32_t);
extern "C" int hp_poll(uint32_t, uint32_t);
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
        hp_cancel(gen);
        hp_end(gen);
        napi_get_undefined(e, &value);
        return value;
    }
    void *input, *dest;
    size_t len;
    if (argc != 2 || napi_get_arraybuffer_info(e, args[1], &input, &len) != napi_ok)
        return Fail(e);
    std::array<uint8_t, 65536> response;
    int n = (reinterpret_cast<uintptr_t>(op) == 3 ? hp_auth_step : hp_ingest)(
        gen, static_cast<uint8_t *>(input), len, response.data(), response.size());
    if (n < 1 && reinterpret_cast<uintptr_t>(op) == 3) {
        static const char *errors[] = {"",
                                       "ACCESSORY_REJECTED",
                                       "HUKS_FAILED",
                                       "CERT_REJECTED",
                                       "CHALLENGE_REJECTED",
                                       "PAIR_CODE_REQUIRED",
                                       "PIN_MISMATCH",
                                       "WIFI_UNSUPPORTED",
                                       "IDENTITY_REQUIRED",
                                       "IAP2_IDENTIFICATION",
                                       "IAP2_SEQUENCE",
                                       "IAP2_ENDPOINT",
                                       "IAP2_PROOF_ORDER",
                                       "IAP2_INVALID_FRAME",
                                       "IAP2_RETRY_LIMIT", "IAP2_RESTART_LIMIT", "IAP2_PEER_RESET",
                                       "IAP2_TRANSPORT_CHANGED", "IAP2_IO_TIMEOUT"};
        napi_throw_error(e, nullptr, errors[n < 0 && n >= -18 ? -n : 1]);
        return nullptr;
    }
    if (n < 0) {
        const char *reason = n == -1 ? "IAP2_LINK_LOST" : n == -3 ? "IAP2_BAD_SYN" :
                             n == -4 ? "IAP2_BAD_ACK" : n == -5 ? "IAP2_RETRY_LIMIT" :
                             n == -6 ? "IAP2_PREFIX" : n == -7 ? "IAP2_HEADER" :
                             n == -8 ? "IAP2_PAYLOAD" : n == -9 ? "IAP2_PEER_RESET" :
                             n == -10 ? "IAP2_EARLY_ACK" : "IAP2_INVALID_FRAME";
        napi_throw_error(e, nullptr, reason);
        return nullptr;
    }
    if (n < 1 || static_cast<size_t>(n) > response.size() ||
        napi_create_arraybuffer(e, n, &dest, &value) != napi_ok)
        return Fail(e);
    memcpy(dest, response.data(), n);
    return value;
}
napi_value Runtime(napi_env e, napi_callback_info info) {
    napi_value args[6], result, part;
    size_t n = 6;
    void *op = nullptr;
    uint32_t g, mode;
    int net;
    if (napi_get_cb_info(e, info, &n, args, nullptr, &op) != napi_ok || n < 2 ||
        napi_get_value_uint32(e, args[0], &g) != napi_ok || !g)
        return Fail(e);
    char first[256]{}, second[64]{};
    auto read = [&](size_t i, char *dst, size_t max) {
        size_t len = 0, got = 0;
        return napi_get_value_string_utf8(e, args[i], nullptr, 0, &len) == napi_ok && len > 0 && len < max &&
               napi_get_value_string_utf8(e, args[i], dst, max, &got) == napi_ok && got == len &&
               strlen(dst) == len;
    };
    switch (reinterpret_cast<uintptr_t>(op)) {
    case 4:
    case 1: {
        if (n != (reinterpret_cast<uintptr_t>(op) == 4 ? 6 : 3) || !read(1, first, sizeof(first)) ||
            !read(2, second, sizeof(second)))
            return Fail(e);
        if (reinterpret_cast<uintptr_t>(op) == 4) {
            char addr[18]{}, code[33]{}, dir[512]{};
            size_t len = 0;
            if (!read(3, addr, sizeof(addr)) || !read(5, dir, sizeof(dir)) ||
                napi_get_value_string_utf8(e, args[4], nullptr, 0, &len) != napi_ok ||
                (len && !read(4, code, sizeof(code))))
                return Fail(e);
            napi_get_boolean(e, hp_auth_start(g, first, second, addr, code, dir), &result);
            std::fill(std::begin(code), std::end(code), 0);
            return result;
        }
        std::array<uint8_t, 98> b{};
        bool ok = hp_credentials(g, first, second, b.data(), b.size());
        if (napi_create_array_with_length(e, ok ? 3 : 0, &result) != napi_ok)
            return Fail(e);
        if (ok) {
            for (unsigned i = 0; i < 2; ++i) {
                if (napi_create_string_utf8(e, reinterpret_cast<const char *>(b.data()) + i * 33,
                                            NAPI_AUTO_LENGTH, &part) != napi_ok ||
                    napi_set_element(e, result, i, part) != napi_ok)
                    return Fail(e);
            }
            if (napi_create_string_utf8(e, b[97] == 4 ? "SAE" : "PSK", NAPI_AUTO_LENGTH, &part) != napi_ok ||
                napi_set_element(e, result, 2, part) != napi_ok)
                return Fail(e);
            b.fill(0);
        }
        return result;
    }
    case 2:
        if (n != 4 || napi_get_value_int32(e, args[1], &net) != napi_ok || !read(2, first, sizeof(first)) ||
            napi_get_value_uint32(e, args[3], &mode) != napi_ok)
            return Fail(e);
        napi_get_boolean(e, hp_run(g, net, first, mode), &result);
        return result;
    default:
        if (n != 2 || napi_get_value_uint32(e, args[1], &mode) != napi_ok)
            return Fail(e);
        napi_create_int32(e, hp_poll(g, mode), &result);
        return result;
    }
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
        {"authStart", nullptr, Runtime, nullptr, nullptr, nullptr, napi_default, reinterpret_cast<void *>(4)},
        {"authStep", nullptr, Link, nullptr, nullptr, nullptr, napi_default, reinterpret_cast<void *>(3)},
        {"credentials", nullptr, Runtime, nullptr, nullptr, nullptr, napi_default,
         reinterpret_cast<void *>(1)},
        {"runSession", nullptr, Runtime, nullptr, nullptr, nullptr, napi_default,
         reinterpret_cast<void *>(2)},
        {"pollSession", nullptr, Runtime, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"inspectWifi", nullptr, Inspect, nullptr, nullptr, nullptr, napi_default, nullptr}};
    return napi_define_properties(e, exports, sizeof(methods) / sizeof(methods[0]), methods) == napi_ok
               ? exports
               : nullptr;
}
napi_module module{1, 0, nullptr, Init, "harmonyplay", nullptr, {nullptr}};
} // namespace
extern "C" __attribute__((constructor)) void RegisterHarmonyPlay() { napi_module_register(&module); }
