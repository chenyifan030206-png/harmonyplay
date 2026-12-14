#include <napi/native_api.h>
#include <multimedia/player_framework/native_avcapability.h>

// Capability descriptors belong to the platform. Do not instantiate an encoder or access the screen.
static napi_value Query(napi_env env, napi_callback_info)
{
    OH_AVCapability *capability = OH_AVCodec_GetCapabilityByCategory("video/avc", true, HARDWARE);
    int level = 0;
    if (capability && OH_AVCapability_IsHardware(capability)) {
        level = OH_AVCapability_AreVideoSizeAndFrameRateSupported(capability, 1280, 720, 30.0) ? 2 : 1;
    }
    napi_value value = nullptr;
    if (napi_create_int32(env, level, &value) != napi_ok) {
        return nullptr;
    }
    return value;
}

static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor query = { "avcLevel", nullptr, Query, nullptr, nullptr, nullptr, napi_default, nullptr };
    if (napi_define_properties(env, exports, 1, &query) != napi_ok) {
        return nullptr;
    }
    return exports;
}

static napi_module module = { 1, 0, nullptr, Init, "hpcodec", nullptr, {nullptr} };

extern "C" __attribute__((constructor)) void RegisterHarmonyPlayCodec()
{
    napi_module_register(&module);
}
