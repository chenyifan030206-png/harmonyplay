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
WifiLease::WifiLease(int id, const char *name, const char *src, const char *dst)
    : net(id), iface(name), local(src), peer(dst), index(if_nametoindex(name)) {}
bool WifiLease::current() const {
    Properties p{};
    Address a, b;
    return index && if_nametoindex(iface.c_str()) == index && snapshot(net, p) && iface == p.ifaceName &&
           a.parse(local.c_str(), index) &&
           (peer.empty() ? routed(p, a, a)
                         : (b.parse(peer.c_str(), index) && !a.matches(b, a.width()) && routed(p, a, b)));
}
// An invite can supply a missing peer only after its source, local listener and receiver ID match.
bool WifiLease::candidate(const char *addr, bool pin) {
    Properties p{};
    Address src, dst;
    if (!current() || !snapshot(net, p) || iface != p.ifaceName || !src.parse(local.c_str(), index) ||
        !dst.parse(addr, index) || src.matches(dst, src.width()) || !routed(p, src, dst))
        return false;
    if (!peer.empty())
        return peer == addr;
    if (pin)
        peer = addr;
    return true;
}

// 0 TCP, 1 UDP, 2 TCP listener, 3 timing socket, 4 multicast DNS.
int WifiLease::open(int mode, uint16_t port) {
    if (mode < 0 || mode > 4 || ((mode < 2) != (port != 0)) || !current())
        return -ENETUNREACH;
    Address src, dst;
    if (!src.parse(local.c_str(), index) ||
        (peer.empty() ? (mode != 2 && mode != 4) : !dst.parse(peer.c_str(), index, port)))
        return -EINVAL;
    const int family = src.s.ss_family;
    const bool v6 = family == AF_INET6;
    int fd;
    if (mode != 4) {
        fd = bindLocal(net, src, (mode == 0 || mode == 2) ? SOCK_STREAM : SOCK_DGRAM, 0);
        if (fd < 0)
            return fd;
        if (mode < 2 && connect(fd, dst.addr(), dst.len) < 0 && errno != EINPROGRESS) {
            int code = -errno;
            close(fd);
            return code;
        }
        if (mode == 2 && listen(fd, 4) != 0) {
            close(fd);
            return -EIO;
        }
        return fd;
    }
    fd = socket(family, SOCK_DGRAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -errno;
    NetConn_NetHandle h{net};
    int one = 1, hops = 255;
    auto opt = [fd](int level, int key, const auto &value) {
        return setsockopt(fd, level, key, &value, sizeof(value)) == 0;
    };
    bool ok = OH_NetConn_BindSocket(fd, &h) == 0 && opt(SOL_SOCKET, SO_REUSEADDR, one);
    if (v6) {
        sockaddr_in6 any{};
        any.sin6_family = AF_INET6;
        any.sin6_port = htons(5353);
        ipv6_mreq join{};
        join.ipv6mr_interface = index;
        inet_pton(AF_INET6, "ff02::fb", &join.ipv6mr_multiaddr);
        ok = ok && opt(IPPROTO_IPV6, IPV6_V6ONLY, one) && opt(IPPROTO_IPV6, IPV6_RECVPKTINFO, one) &&
             opt(IPPROTO_IPV6, IPV6_RECVHOPLIMIT, one) && opt(IPPROTO_IPV6, IPV6_MULTICAST_IF, index) &&
             opt(IPPROTO_IPV6, IPV6_MULTICAST_HOPS, hops) &&
             bind(fd, reinterpret_cast<sockaddr *>(&any), sizeof(any)) == 0 &&
             opt(IPPROTO_IPV6, IPV6_JOIN_GROUP, join);
    } else {
        sockaddr_in any{};
        any.sin_family = AF_INET;
        any.sin_port = htons(5353);
        ip_mreqn join{};
        join.imr_ifindex = index;
        memcpy(&join.imr_address, src.bytes, 4);
        inet_pton(AF_INET, "224.0.0.251", &join.imr_multiaddr);
        ok = ok && opt(IPPROTO_IP, IP_PKTINFO, one) && opt(IPPROTO_IP, IP_RECVTTL, one) &&
             opt(IPPROTO_IP, IP_MULTICAST_IF, join) && opt(IPPROTO_IP, IP_MULTICAST_TTL, hops) &&
             bind(fd, reinterpret_cast<sockaddr *>(&any), sizeof(any)) == 0 &&
             opt(IPPROTO_IP, IP_ADD_MEMBERSHIP, join);
    }
    if (!ok) {
        close(fd);
        return -EADDRNOTAVAIL;
    }
    return fd;
}
int WifiLease::receive(int fd, uint8_t *out, size_t cap, char *source) {
    sockaddr_storage from{};
    alignas(cmsghdr) unsigned char meta[256]{};
    iovec iov{out, cap};
    msghdr msg{};
    msg.msg_name = &from;
    msg.msg_namelen = sizeof(from);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = meta;
    msg.msg_controllen = sizeof(meta);
    auto n = recvmsg(fd, &msg, MSG_DONTWAIT);
    if (n < 0)
        return errno == EAGAIN || errno == EINTR ? 0 : -errno;
    if (n < 12 || (msg.msg_flags & (MSG_CTRUNC | MSG_TRUNC)))
        return 0;
    auto &a = reinterpret_cast<sockaddr_in &>(from);
    auto &b = reinterpret_cast<sockaddr_in6 &>(from);
    char addr[INET6_ADDRSTRLEN]{};
    if (from.ss_family == AF_INET) {
        if (a.sin_port != htons(5353) || !inet_ntop(AF_INET, &a.sin_addr, addr, sizeof(addr)))
            return 0;
    } else if (from.ss_family != AF_INET6 || b.sin6_port != htons(5353) || b.sin6_scope_id != index ||
               !inet_ntop(AF_INET6, &b.sin6_addr, addr, sizeof(addr)))
        return 0;
    unsigned nic = 0;
    int hops = 0;
    for (auto c = CMSG_FIRSTHDR(&msg); c; c = CMSG_NXTHDR(&msg, c)) {
        if (c->cmsg_level == IPPROTO_IP && c->cmsg_type == IP_PKTINFO &&
            c->cmsg_len >= CMSG_LEN(sizeof(in_pktinfo)))
            nic = reinterpret_cast<in_pktinfo *>(CMSG_DATA(c))->ipi_ifindex;
        if (c->cmsg_level == IPPROTO_IPV6 && c->cmsg_type == IPV6_PKTINFO &&
            c->cmsg_len >= CMSG_LEN(sizeof(in6_pktinfo)))
            nic = reinterpret_cast<in6_pktinfo *>(CMSG_DATA(c))->ipi6_ifindex;
        if (((c->cmsg_level == IPPROTO_IP && c->cmsg_type == IP_TTL) ||
             (c->cmsg_level == IPPROTO_IPV6 && c->cmsg_type == IPV6_HOPLIMIT)) &&
            c->cmsg_len >= CMSG_LEN(sizeof(int)))
            memcpy(&hops, CMSG_DATA(c), sizeof(hops));
    }
    if (hops != 255 || nic != index || !candidate(addr, false)) return 0;
    // Caller provides INET6_ADDRSTRLEN bytes. Never expose this value to logs.
    std::copy_n(addr, INET6_ADDRSTRLEN, source);
    return static_cast<int>(n);
}
extern "C" unsigned hp_select(int bits, int net, const char *iface, const char *peer, char *out, size_t cap) {
    Properties p{};
    Address dst;
    unsigned index = if_nametoindex(iface);
    if (!index || !snapshot(net, p) || strcmp(iface, p.ifaceName) || (*peer && !dst.parse(peer, index)))
        return 0;
    bool found = false;
    for (int i = 0; i < p.netAddrListSize; ++i) {
        Address src;
        if (!src.parse(p.netAddrList[i].address, index) || src.width() != bits ||
            (*peer ? (src.matches(dst, src.width()) || !routed(p, src, dst)) : !routed(p, src, src)))
            continue;
        if (found || !inet_ntop(src.s.ss_family, src.bytes, out, cap))
            return 0;
        found = true;
    }
    return found ? index : 0;
}
} // namespace hp
extern "C" hp::WifiLease *hp_lease(int id, const char *name, const char *src, const char *dst) {
    return new hp::WifiLease(id, name, src, dst);
}
extern "C" bool hp_candidate(hp::WifiLease *l, const char *addr, bool pin) { return l->candidate(addr, pin); }
extern "C" void hp_release(hp::WifiLease *l) { delete l; }
extern "C" bool hp_current(hp::WifiLease *l) { return l->current(); }
extern "C" int hp_open(hp::WifiLease *l, int mode, uint16_t port) { return l->open(mode, port); }
extern "C" int hp_dns_read(hp::WifiLease *l, int fd, uint8_t *out, size_t cap, char *source) {
    return l->receive(fd, out, cap, source);
}
