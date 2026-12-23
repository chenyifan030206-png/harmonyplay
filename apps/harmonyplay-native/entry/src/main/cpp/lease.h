#pragma once
#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

namespace hp {
// Owned by one native runtime. Every successful open transfers one FD to Rust.
class WifiLease {
    int net;
    std::string iface;
    std::string local, peer;
    unsigned index;

  public:
    WifiLease(int netId, const char *name, const char *src, const char *dst);
    bool current() const;
    bool candidate(const char *addr, bool pin);
    int open(int mode, uint16_t port);
    int receive(int fd, uint8_t *out, size_t cap, char *source);
};
int inspectWifi(int net);
} // namespace hp
