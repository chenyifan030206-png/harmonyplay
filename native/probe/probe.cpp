#include "probe.h"
static constexpr uint32_t transform(uint32_t value) { return value ^ 0x48500001u; }
static_assert(transform(42u) == 0x4850002bu, "ABI test vector");
extern "C" uint32_t hp_probe_v1(uint32_t value) { return transform(value); }
