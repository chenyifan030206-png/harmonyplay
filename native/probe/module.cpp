#include "napi/native_api.h"
#include "probe.h"

static napi_value Probe(napi_env env, napi_callback_info info) {
    size_t count = 2;
    napi_value values[2] = {};
    double number = 0;
    uint32_t input = 0;
    if (napi_get_cb_info(env, info, &count, values, nullptr, nullptr) != napi_ok ||
        count != 1 || napi_get_value_double(env, values[0], &number) != napi_ok ||
        napi_get_value_uint32(env, values[0], &input) != napi_ok || number != input) {
        napi_throw_type_error(env, nullptr, "Expected uint32");
        return nullptr;
    }
    napi_value output = nullptr;
    return napi_create_uint32(env, hp_probe_v1(input), &output) == napi_ok ? output : nullptr;
}
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor fn = {"probe", nullptr, Probe, nullptr, nullptr, nullptr, napi_default, nullptr};
    return napi_define_properties(env, exports, 1, &fn) == napi_ok ? exports : nullptr;
}
static napi_module module = {1, 0, nullptr, Init, "hpprobe", nullptr, {0}};
extern "C" __attribute__((constructor)) void RegisterHarmonyPlayProbe() {
    napi_module_register(&module);
}
