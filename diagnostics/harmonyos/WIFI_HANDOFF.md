# 从蓝牙媒体到局域网会话：证据边界

蓝牙媒体已播放只说明音频路由工作。旧摘要中 WIFI_STATE 是一次公开查询有回执，APP_SOCKET 是本机 UDP 自回环；并不提供系统入网确认、应用所见网络、地址分配、指定网络绑定、远端 TCP 或显示证据。原生应用的观察也不能替代 Android 兼容环境里另一应用的专属网络日志。

## 上游定位

本次审查 [HyperCar 0.1.0.697，f35a653](https://github.com/fw867/hypercar/tree/f35a65315201394ed729258f418142fd09825cf9)，不是对手机所装版本的认定。该项目为 [GPL-3.0](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/LICENSE)，本次借鉴阶段划分与可观测失败分类，独立实现公开接口检查，无 Kotlin/Rust 源码、专有认证代码、上游资源或二进制移入。

- [HyperCarRepo.kt 105–114](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L105-L114) 描述蓝牙唤起、协议协商、网络绑定、控制会话和编码送帧的不同层。[5933–5992](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L5933-L5992) 在候选网络参数齐备时才进入连接提示；已有网络还可能走 [5831–5885](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L5831-L5885) 复核与复用。
- [WifiJoiner.kt 282–441](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/net/WifiJoiner.kt#L282-L441) 不把外网能力当局域网的必要条件；分别观察网络、可用性和参数回调。[641–643、716–758](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/net/WifiJoiner.kt#L641-L758) 区分地址就绪、网络核验、进程绑定。
- [WifiJoinDiagnostics.kt 53–87](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/net/WifiJoinDiagnostics.kt#L53-L87) 和 [245–255](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/net/WifiJoinDiagnostics.kt#L245-L255) 记录单次请求与系统分类。[SpecifierJoinFailure.kt 25–54](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/net/SpecifierJoinFailure.kt#L25-L54) 区分未回调、不可用与系统归因。BMW 的 [BmwWifiRejoin.kt](https://github.com/fw867/hypercar/blob/f35a65315201394ed729258f418142fd09825cf9/app/src/main/java/io/github/hypercar/session/BmwWifiRejoin.kt) 不接受旧句柄直接充当新连接。[#195](https://github.com/fw867/hypercar/issues/195) 与 [#257](https://github.com/fw867/hypercar/issues/257) 是其他现场，不能直接解释本机现象。

## 判读一次尝试

| 证据 | 可以判断 | 仍需核实 |
|---|---|---|
| JOIN_INTENT，没有 REQUEST_SUBMITTED | 记录出现连接意图 | 可复用网络、流程提前结束或日志不完整均可能；没有证据确认系统收到了请求 |
| CALLBACK_UNAVAILABLE | 系统报告网络不可用 | 不是用户拒绝的证据。检查显式 FRAMEWORK_USER_REJECT、AP_NOT_FOUND、AP_NO_RESPONSE、ASSOCIATION、AUTHENTICATION、IP_PROVISIONING 等对应分类（均带 FRAMEWORK_ 前缀） |
| CALLBACK_AVAILABLE / CALLBACK_LINK_PROPERTIES | 收到了网络或属性回调 | 需看 VERIFY_*、BIND_PRECHECK_*、BIND_*；仅有回调不等于可用地址或绑定成功 |
| BIND_OK / BIND_ALREADY_BOUND | 此次记录报告进程绑定 | 如随后失去网络，检查是否来自旧请求。若绑定稳定，下一层才是目标可达与授权会话 |
| CALLBACK_LOST / REQUEST_LOST | 网络丢失被报告 | 不代表车机主动拒绝。LOST_IGNORED 是旧回调等被忽略的情况，不当作断链 |
| 本机 ROUTE_CELLULAR + WIFI_SOCKET_BOUND | 可以同时存在默认蜂窝和本机可绑定的 Wi-Fi | 不代表目标车机热点，不代表对端可达 |
| 本机 EMPTY_ADDRESSES / IPV6_ONLY | 该次取样未提供地址，或只见 IPv6 | 不等于 DHCP 失败。第一版测试台只处理私网 IPv4 |
| 本机 WIFI_NO_LONGER_VISIBLE / HANDLE_CHANGED | 应用所见网络消失或句柄变化 | 不能判定同一 SSID，更不判断是车机断网 |
| 台架 TCP_CONNECTED → PEER_MATCH → BENCH_FRAME_WRITTEN → BENCH_ACK_MATCH | 单个自有测试端接受连接、标记匹配、写入、返回图像校验回执 | 与车机协议、认证、首帧解码和触控无关 |

## 原生试验的取舍

使用华为 [Network Kit 网络管理](https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-net-connection/) 和 [Socket API](https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-socket/) 枚举应用可见网络、读取默认路由和链路地址、绑定单个套接字，不使用 setAppNet。60 秒仅前台采样；单次检查限时 4 秒。状态发生变化时记类别和相对秒数，未监听到的短暂变化可能遗漏。绑定成功不是目标身份验证；无明确信息时不猜测网络、也不回退默认蜂窝连接。

车内路径不拨号连接。离车路径仅在用户手动选择并填写专用电脑工具提供的信息后使用，拒绝多 Wi-Fi、多个私网地址、同机、网段/广播地址、已知网关和非同子网目标。固定单端口、一次连接，先检查目标与绑定，再核对对端测试标记；连接最多 3.5 秒，总预算 8 秒，切换后台立即结束。不会模拟 Apple 设备或广播车辆服务。原版投屏阶段维持 UNTESTED，独立报告不会送入已有的 schema 1 上传队列。

[Apple CarPlay](https://developer.apple.com/carplay/) 公开入口面向 iPhone 应用及车载系统合作。当前工程没有经核实可用于鸿蒙手机充当手机端的授权会话提供方。没有这样的协议入口及可验证的协商结果，不能凭蓝牙音乐、本地 Wi-Fi 或同网段测试程序宣布车辆已连接。下一步优先依据同一轮 HyperCar 的日志判断实际卡点，若有受支持的接口，再按其授权条件接入真实会话，并基于真实事件分别报告对端连接、首帧、回触与驻车测试结果。
