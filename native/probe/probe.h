#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
// Versioned, scalar-only ABI. This is an interop test, never an authentication decision.
uint32_t hp_probe_v1(uint32_t value);
#ifdef __cplusplus
}
#endif
