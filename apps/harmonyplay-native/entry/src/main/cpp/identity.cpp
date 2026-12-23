// The local controller signs pairing transcripts. No private key export or JS signing API.
#include <array>
#include <cstring>
#include <huks/native_huks_api.h>
#include <huks/native_huks_param.h>
#include <mutex>
namespace {
std::mutex lock;
uint8_t label[] = "HarmonyPlay.Controller.v1";
OH_Huks_Blob alias{sizeof(label) - 1, label};
struct Parameters {
    OH_Huks_ParamSet *p = nullptr;
    ~Parameters() { OH_Huks_FreeParamSet(&p); }
    bool build(bool generating) {
        OH_Huks_Param a[4]{};
        a[0].tag = OH_HUKS_TAG_ALGORITHM;
        a[0].uint32Param = OH_HUKS_ALG_ED25519;
        a[1].tag = OH_HUKS_TAG_PURPOSE;
        a[1].uint32Param =
            generating ? OH_HUKS_KEY_PURPOSE_SIGN | OH_HUKS_KEY_PURPOSE_VERIFY : OH_HUKS_KEY_PURPOSE_SIGN;
        a[2].tag = OH_HUKS_TAG_DIGEST;
        a[2].uint32Param = OH_HUKS_DIGEST_NONE;
        a[3].tag = OH_HUKS_TAG_KEY_SIZE;
        a[3].uint32Param = OH_HUKS_CURVE25519_KEY_SIZE_256;
        return !OH_Huks_InitParamSet(&p).errorCode &&
               !OH_Huks_AddParams(p, a, generating ? 4 : 3).errorCode && !OH_Huks_BuildParamSet(&p).errorCode;
    }
};
} // namespace
extern "C" bool hp_controller(uint8_t *out, bool enroll) {
    std::lock_guard<std::mutex> g(lock);
    auto code = OH_Huks_IsKeyItemExist(&alias, nullptr).errorCode;
    if (code == OH_HUKS_ERR_CODE_ITEM_NOT_EXIST && enroll) {
        Parameters params;
        if (!params.build(true) || OH_Huks_GenerateKeyItem(&alias, params.p, nullptr).errorCode)
            return false;
    } else if (code)
        return false;
    uint8_t data[128]{};
    OH_Huks_Blob pub{sizeof(data), data};
    if (OH_Huks_ExportPublicKeyItem(&alias, nullptr, &pub).errorCode)
        return false;
    constexpr uint8_t spki[] = {0x30, 0x2a, 0x30, 5, 6, 3, 0x2b, 0x65, 0x70, 3, 0x21, 0};
    // Accept a raw Ed25519 public key or its exact RFC 8410 SPKI. Every HUKS
    // signature is verified against these bytes before it can leave the app.
    if (pub.size == 32) {
        memcpy(out, data, 32);
        return true;
    }
    if (pub.size != 44 || memcmp(data, spki, sizeof(spki)))
        return false;
    memcpy(out, data + sizeof(spki), 32);
    return true;
}
extern "C" bool hp_sign(const uint8_t *data, size_t len, uint8_t *out) {
    if (!len || len > 1024)
        return false;
    std::lock_guard<std::mutex> g(lock);
    Parameters params;
    uint8_t raw[8]{};
    OH_Huks_Blob handle{sizeof(raw), raw}, input{static_cast<uint32_t>(len), const_cast<uint8_t *>(data)},
        signature{64, out};
    if (!params.build(false) || OH_Huks_InitSession(&alias, params.p, &handle, nullptr).errorCode)
        return false;
    if (OH_Huks_FinishSession(&handle, params.p, &input, &signature).errorCode) {
        OH_Huks_AbortSession(&handle, params.p);
        return false;
    }
    return signature.size == 64;
}
