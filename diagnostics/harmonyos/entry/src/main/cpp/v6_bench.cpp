// Public NDK only. One foreground IPv6 bench exchange. All network operations are nonblocking;
// ArkTS owns the absolute deadline, lease checks and cancellation. No DNS, proxy or default-route retry.
#include <napi/native_api.h>
#include <network/netmanager/net_connection.h>
#include <arpa/inet.h>
#include <cerrno>
#include <cstring>
#include <ifaddrs.h>
#include <net/if.h>
#include <poll.h>
#include <string>
#include <sys/socket.h>
#include <unistd.h>

namespace {
const char *Failure(int n)
{
    switch (n) {
        case EACCES: case EPERM: return "PERMISSION_DENIED";
        case ENETUNREACH: return "TCP_ENETUNREACH";
        case EHOSTUNREACH: return "TCP_HOST_UNREACHABLE";
        case ETIMEDOUT: return "TCP_TIMEOUT";
        case ECONNREFUSED: return "TCP_REFUSED";
        case EAFNOSUPPORT: case ENOSYS: return "API_UNSUPPORTED";
        default: return "SOCKET_ERROR";
    }
}

bool ValidLine(const std::string &s, const std::string &prefix)
{
    return s.size() == prefix.size() + 98 && s.compare(0, prefix.size(), prefix) == 0 &&
        s[prefix.size()+32] == ' ' && s.back() == '\n' &&
        s.find_first_not_of("0123456789abcdef", prefix.size()) == prefix.size()+32 &&
        s.find_first_not_of("0123456789abcdef", prefix.size()+33) == s.size()-1;
}

bool Ula(const in6_addr &a) { return (a.s6_addr[0] & 0xfeU) == 0xfcU; }
bool Owned(const std::string &iface, const in6_addr &address)
{
    ifaddrs *items = nullptr;
    if (getifaddrs(&items) < 0) return false;
    bool matched = false;
    for (auto *p = items; p; p = p->ifa_next) {
        if (!p->ifa_addr || !p->ifa_name || p->ifa_addr->sa_family != AF_INET6 || iface != p->ifa_name) continue;
        const auto *entry = reinterpret_cast<const sockaddr_in6 *>(p->ifa_addr);
        if (IN6_ARE_ADDR_EQUAL(&entry->sin6_addr, &address)) { matched = true; break; }
    }
    freeifaddrs(items);
    if (!matched) errno = EADDRNOTAVAIL;
    return matched;
}

class ScopedBench {
    int fd = -1;
    enum Phase { BOUND, CONNECTING, WRITING, READING, DONE } phase = DONE;
    sockaddr_in6 local{}, remote{};
    std::string iface, request, expected;
    unsigned index = 0;
    size_t written = 0, received = 0;
    bool Check(bool connected)
    {
        if (index == 0 || if_nametoindex(iface.c_str()) != index) return false;
        sockaddr_in6 a{};
        socklen_t n = sizeof(a);
        if (getsockname(fd, reinterpret_cast<sockaddr *>(&a), &n) < 0 || n != sizeof(a) ||
            a.sin6_family != AF_INET6 || a.sin6_port == 0 || a.sin6_scope_id != local.sin6_scope_id ||
            !IN6_ARE_ADDR_EQUAL(&local.sin6_addr, &a.sin6_addr)) return false;
        if (!connected) return true;
        return getpeername(fd, reinterpret_cast<sockaddr *>(&a), &n) == 0 && n == sizeof(a) &&
            a.sin6_family == AF_INET6 && a.sin6_port == remote.sin6_port &&
            a.sin6_scope_id == remote.sin6_scope_id && IN6_ARE_ADDR_EQUAL(&remote.sin6_addr, &a.sin6_addr);
    }
public:
    int run = 0;
    ~ScopedBench() { Close(); }
    void Close()
    {
        if (fd >= 0) close(fd);
        fd = -1; run = 0; phase = DONE; request.clear(); expected.clear();
    }
    const char *Bind(int id, int net, const std::string &name, const std::string &src,
        const std::string &dst, int port, const std::string &line, const std::string &ack)
    {
        if (fd >= 0 || id <= 0 || net <= 0 || name.empty() || name.size() >= IF_NAMESIZE ||
            port < 1024 || port > 65535 || !ValidLine(line, "HP028 ") || !ValidLine(ack, "HP028-ACK ") ||
            line.compare(6, 32, ack, 10, 32) != 0) return "INVALID_INPUT";
        local = {}; remote = {};
        local.sin6_family = remote.sin6_family = AF_INET6;
        if (inet_pton(AF_INET6, src.c_str(), &local.sin6_addr) != 1 || inet_pton(AF_INET6, dst.c_str(), &remote.sin6_addr) != 1 ||
            IN6_ARE_ADDR_EQUAL(&local.sin6_addr, &remote.sin6_addr)) return "INVALID_INPUT";
        iface = name;
        index = if_nametoindex(name.c_str());
        if (index == 0) return errno == EPERM || errno == EACCES ? "PERMISSION_DENIED" : "SCOPE_UNSUPPORTED";
        if (IN6_IS_ADDR_LINKLOCAL(&remote.sin6_addr) && IN6_IS_ADDR_LINKLOCAL(&local.sin6_addr)) {
            local.sin6_scope_id = remote.sin6_scope_id = index;
        } else if (!Ula(local.sin6_addr) || !Ula(remote.sin6_addr)) return "SCOPE_MISMATCH";
        if (!Owned(name, local.sin6_addr)) return errno == EACCES || errno == EPERM ? "PERMISSION_DENIED" : "SOURCE_UNVERIFIED";
        remote.sin6_port = htons(static_cast<uint16_t>(port));
        fd = socket(AF_INET6, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
        if (fd < 0) return Failure(errno);
        run = id;
        if (bind(fd, reinterpret_cast<sockaddr *>(&local), sizeof(local)) != 0) return Failure(errno);
        NetConn_NetHandle handle{net};
        const auto rc = OH_NetConn_BindSocket(fd, &handle);
        if (rc != 0) return rc == 201 ? "PERMISSION_DENIED" : rc == 401 ? "BIND_ERROR_401" :
            rc == 2100002 ? "BIND_ERROR_2100002" : rc == 2100003 ? "BIND_ERROR_2100003" : "NETWORK_BIND_FAILED";
        if (!Check(false)) return "SCOPE_MISMATCH";
        request = line; expected = ack; written = received = 0;
        phase = BOUND;
        return "BOUND";
    }
    const char *Step()
    {
        if (phase == BOUND) {
            if (!Check(false)) return "SCOPE_MISMATCH";
            const int rc = connect(fd, reinterpret_cast<sockaddr *>(&remote), sizeof(remote));
            if (rc != 0 && errno != EINPROGRESS) return Failure(errno);
            phase = CONNECTING;
        }
        if (phase == CONNECTING) {
            pollfd item{fd, POLLOUT, 0};
            const auto rc = poll(&item, 1, 0);
            if (rc == 0 || (rc < 0 && errno == EINTR)) return "WAIT";
            if (rc < 0) return Failure(errno);
            int error = 0;
            socklen_t size = sizeof(error);
            if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) < 0) return Failure(errno);
            if (error) return Failure(error);
            if (!Check(true)) return "SCOPE_MISMATCH";
            phase = WRITING;
            return "CONNECTED"; // ArkTS revalidates lease before the next step.
        }
        if (phase == WRITING) {
            if (!Check(true)) return "SCOPE_MISMATCH";
            const auto n = send(fd, request.data() + written, request.size() - written, MSG_NOSIGNAL);
            if (n < 0 && (errno == EAGAIN || errno == EINTR)) return "WAIT";
            if (n <= 0) return n == 0 ? "WRITE_FAILED" : Failure(errno);
            written += static_cast<size_t>(n);
            if (written < request.size()) return "WAIT";
            phase = READING;
        }
        if (phase != READING) return "INVALID_STATE";
        char buf[129];
        const auto n = recv(fd, buf, sizeof(buf), MSG_DONTWAIT);
        if (n < 0 && (errno == EAGAIN || errno == EINTR)) return "WAIT";
        if (n < 0) return Failure(errno);
        if (n == 0 || static_cast<size_t>(n) > expected.size() - received ||
            std::memcmp(expected.data() + received, buf, static_cast<size_t>(n)) != 0) return "BENCH_ACK_MISMATCH";
        received += static_cast<size_t>(n);
        if (received < expected.size()) return "WAIT";
        phase = DONE;
        return "ACK";
    }
};

thread_local ScopedBench bench;
napi_value String(napi_env env, const char *s)
{
    napi_value out = nullptr;
    napi_create_string_utf8(env, s, NAPI_AUTO_LENGTH, &out);
    return out;
}
std::string Read(napi_env env, napi_value v)
{
    char text[130]{};
    size_t size = 0;
    if (napi_get_value_string_utf8(env, v, text, sizeof(text), &size) != napi_ok ||
        size > 128 || size != strlen(text)) return {};
    return std::string(text, size);
}
napi_value Start(napi_env env, napi_callback_info info)
{
    napi_value args[8]{};
    size_t count = 8;
    int32_t id, net, port;
    if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 8 ||
        napi_get_value_int32(env, args[0], &id) != napi_ok || napi_get_value_int32(env, args[1], &net) != napi_ok ||
        napi_get_value_int32(env, args[5], &port) != napi_ok || bench.run != 0) return String(env,"INVALID_INPUT");
    const char *rc = bench.Bind(id, net, Read(env,args[2]), Read(env,args[3]), Read(env,args[4]), port,
        Read(env,args[6]), Read(env,args[7]));
    if (strcmp(rc,"BOUND") != 0) bench.Close();
    return String(env, rc);
}
int GetRun(napi_env env, napi_callback_info info)
{
    napi_value v{};
    size_t count = 1;
    int32_t id;
    return napi_get_cb_info(env,info,&count,&v,nullptr,nullptr) == napi_ok && count == 1 &&
        napi_get_value_int32(env,v,&id) == napi_ok ? id : -1;
}
napi_value Step(napi_env env, napi_callback_info info)
{
    const int id = GetRun(env,info);
    return String(env, id > 0 && id == bench.run ? bench.Step() : "STALE");
}
napi_value Close(napi_env env, napi_callback_info info)
{
    if (bench.run == GetRun(env,info)) bench.Close();
    napi_value out{};
    napi_get_undefined(env,&out);
    return out;
}
napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor methods[] = {
        {"bind6",nullptr,Start,nullptr,nullptr,nullptr,napi_default,nullptr},
        {"step6",nullptr,Step,nullptr,nullptr,nullptr,napi_default,nullptr},
        {"close6",nullptr,Close,nullptr,nullptr,nullptr,napi_default,nullptr}
    };
    return napi_define_properties(env,exports,3,methods) == napi_ok ? exports : nullptr;
}
napi_module hpModule{1,0,nullptr,Init,"hpbench",nullptr,{nullptr}};
}
extern "C" __attribute__((constructor)) void RegisterLinkProbeBench() { napi_module_register(&hpModule); }
