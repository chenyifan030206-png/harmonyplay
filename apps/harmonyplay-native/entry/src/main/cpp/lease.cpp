// Derived from PR #10 v6_bench.cpp. No peer address is obtained from the UI.
#include "lease.h"
#include <algorithm>
#include <arpa/inet.h>
#include <cerrno>
#include <cstring>
#include <net/if.h>
#include <network/netmanager/net_connection.h>
#include <unistd.h>

namespace hp {
namespace {
using Properties = NetConn_ConnectionProperties;
bool snapshot(int net, Properties &p) {
    NetConn_NetHandle h{net};
    NetConn_NetCapabilities caps{};
    if (net <= 0 || OH_NetConn_GetNetCapabilities(&h, &caps) != 0 || caps.bearerTypesSize != 1 ||
        caps.bearerTypes[0] != NETCONN_BEARER_WIFI || OH_NetConn_GetConnectionProperties(&h, &p) != 0)
        return false;
    return p.netAddrListSize >= 0 && p.netAddrListSize <= NETCONN_MAX_ADDR_SIZE && p.routeListSize >= 0 &&
           p.routeListSize <= NETCONN_MAX_ROUTE_SIZE && if_nametoindex(p.ifaceName) != 0;
}
struct Address {
    sockaddr_storage s{};
    socklen_t len = 0;
    uint8_t *bytes = nullptr;
    bool parse(const char *text, unsigned scope, uint16_t port = 0) {
        auto &v4 = reinterpret_cast<sockaddr_in &>(s);
        auto &v6 = reinterpret_cast<sockaddr_in6 &>(s);
        if (inet_pton(AF_INET, text, &v4.sin_addr) == 1) {
            uint32_t ip = ntohl(v4.sin_addr.s_addr);
            if ((ip >> 24) == 0 || (ip >> 24) == 127 || (ip >> 28) >= 14)
                return false;
            v4.sin_family = AF_INET;
            v4.sin_port = htons(port);
            len = sizeof(v4);
            bytes = reinterpret_cast<uint8_t *>(&v4.sin_addr);
        } else {
            std::string address(text);
            auto pos = address.find('%');
            if (pos != std::string::npos) {
                const auto zone = address.substr(pos + 1);
                if (zone.empty() || (zone != std::to_string(scope) && if_nametoindex(zone.c_str()) != scope))
                    return false;
                address.resize(pos);
            }
            if (!scope || inet_pton(AF_INET6, address.c_str(), &v6.sin6_addr) != 1 ||
                !IN6_IS_ADDR_LINKLOCAL(&v6.sin6_addr))
                return false;
            v6.sin6_family = AF_INET6;
            v6.sin6_scope_id = scope;
            v6.sin6_port = htons(port);
            len = sizeof(v6);
            bytes = v6.sin6_addr.s6_addr;
        }
        return true;
    }
    bool matches(const Address &other, int bits) const {
        if (len != other.len || bits < 1 || bits > width())
            return false;
        for (int i = 0; i < bits; i++)
            if ((bytes[i / 8] ^ other.bytes[i / 8]) & (128 >> (i % 8)))
                return false;
        return true;
    }
    int width() const { return s.ss_family == AF_INET ? 32 : 128; }
    sockaddr *addr() { return reinterpret_cast<sockaddr *>(&s); }
};
bool routed(const Properties &p, const Address &src, const Address &peer) {
    const auto scope = if_nametoindex(p.ifaceName);
    bool member = false;
    for (int i = 0; i < p.netAddrListSize; i++) {
        auto &a = p.netAddrList[i];
        Address local;
        if (local.parse(a.address, scope) && local.matches(src, src.width()) &&
            src.matches(peer, a.prefixlen)) {
            if (peer.width() == 32 && a.prefixlen < 31) {
                uint32_t ip;
                memcpy(&ip, peer.bytes, sizeof(ip));
                uint32_t hostMask = UINT32_MAX >> a.prefixlen;
                uint32_t host = ntohl(ip) & hostMask;
                if (!host || host == hostMask)
                    continue;
            }
            member = true;
        }
    }
    if (!member)
        return false;
    for (int i = 0; i < p.routeListSize; i++) {
        const auto &r = p.routeList[i];
        Address dst;
        if (!r.isDefaultRoute && !r.hasGateway && !strcmp(r.iface, p.ifaceName) &&
            dst.parse(r.destination.address, scope) && dst.matches(peer, r.destination.prefixlen) &&
            dst.matches(src, r.destination.prefixlen))
            return true;
    }
    return false;
}
int bindLocal(int net, Address &src, int kind, uint16_t port) {
    int fd = socket(src.s.ss_family, kind | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -errno;
    NetConn_NetHandle handle{net};
    sockaddr_storage got{};
    socklen_t n = sizeof(got);
    if (OH_NetConn_BindSocket(fd, &handle) != 0 || bind(fd, src.addr(), src.len) != 0 ||
        getsockname(fd, reinterpret_cast<sockaddr *>(&got), &n) != 0 || n != src.len ||
        got.ss_family != src.s.ss_family) {
        close(fd);
        return -EADDRNOTAVAIL;
    }
    auto &a = reinterpret_cast<sockaddr_in &>(got);
    auto &b = reinterpret_cast<sockaddr_in6 &>(got);
    bool v4 = got.ss_family == AF_INET;
    auto assigned = ntohs(v4 ? a.sin_port : b.sin6_port);
    if (!assigned || (port && assigned != port) ||
        (v4 ? memcmp(&a.sin_addr, src.bytes, 4) != 0
            : b.sin6_scope_id != reinterpret_cast<sockaddr_in6 &>(src.s).sin6_scope_id ||
                  memcmp(&b.sin6_addr, src.bytes, 16))) {
        close(fd);
        return -EADDRNOTAVAIL;
    }
    return fd;
}
} // namespace

// Only bind and read back local UDP sockets. No datagrams, no inferred peer.
int inspectWifi(int net) {
    Properties p{};
    if (!snapshot(net, p))
        return -1;
    int flags = 0;
    for (int i = 0; i < p.netAddrListSize; i++) {
        Address src;
        if (!src.parse(p.netAddrList[i].address, if_nametoindex(p.ifaceName)))
            continue;
        const int shift = src.width() == 32 ? 0 : 3;
        flags |= 1 << shift;
        if (routed(p, src, src))
            flags |= 2 << shift;
        int fd = bindLocal(net, src, SOCK_DGRAM, 0);
        if (fd >= 0) {
            flags |= 4 << shift;
            close(fd);
        }
    }
    Properties after{};
    return snapshot(net, after) && !strcmp(after.ifaceName, p.ifaceName) ? flags : -1;
}
int WifiLease::open(uint32_t generation, const std::string &local, const std::string &peer, uint16_t port,
                    bool udp, uint16_t timingPort) {
    std::lock_guard<std::mutex> guard(mutex);
    Properties p{};
    if (!owner || owner != generation || !port || descriptors.size() >= 32 || !snapshot(net, p) ||
        iface != p.ifaceName || (timingPort && !udp))
        return -EINVAL;
    unsigned scope = if_nametoindex(p.ifaceName);
    Address src, dst;
    if (!src.parse(local.c_str(), scope, timingPort) || !dst.parse(peer.c_str(), scope, port) ||
        src.matches(dst, src.width()) || !routed(p, src, dst))
        return -ENETUNREACH;
    int fd = bindLocal(net, src, udp ? SOCK_DGRAM : SOCK_STREAM, timingPort);
    if (fd < 0)
        return fd;
    if (connect(fd, dst.addr(), dst.len) < 0 && errno != EINPROGRESS) {
        int rc = -errno;
        close(fd);
        return rc;
    }
    // A pending TCP connect still requires SO_ERROR and peer verification by the session.
    descriptors.push_back(fd);
    return fd;
}
void WifiLease::invalidate() {
    std::lock_guard<std::mutex> guard(mutex);
    owner = 0;
    for (int fd : descriptors) {
        shutdown(fd, SHUT_RDWR);
        close(fd);
    }
    descriptors.clear();
}
} // namespace hp
