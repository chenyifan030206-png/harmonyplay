#pragma once
#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

namespace hp {
// A lease never falls back to the default network. All calls run on a worker.
// Descriptors are borrowed only until invalidate. No detach or implicit transfer.
class WifiLease {
    std::mutex mutex;
    int net;
    uint32_t owner;
    std::string iface;
    std::vector<int> descriptors;

  public:
    WifiLease(uint32_t generation, int netId, std::string name)
        : net(netId), owner(generation), iface(std::move(name)) {}
    ~WifiLease() { invalidate(); }
    void invalidate();
    int open(uint32_t generation, const std::string &local, const std::string &peer, uint16_t port, bool udp,
             uint16_t timingPort = 0);
};
int inspectWifi(int net);
} // namespace hp
