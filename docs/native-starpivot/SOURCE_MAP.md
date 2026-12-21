# 原生产品源码与移植边界

唯一规范为 [PR #11 固定稿](https://github.com/chenyifan030206-png/harmonyplay/blob/c7ad875f073779abdc3d19b1abb4c6888b7fdb8f/docs/native-starpivot/EXECUTION_SPEC_CN.md)。开发分支直接派生自该提交，父提交为 #10 的 92435bb58f54dcd3995f1f075742767b6d7162d6。工程位于 apps/harmonyplay-native。下表中的 ets、cpp 均相对于该工程的 entry/src/main。

## 历史依据

- #2 和 #3 记录 Windows 商业构建恢复、原生会话缺口。#4 离线模拟器不参与构建。#5 至 #7 记录原生独立包、AppTest 仅测试渠道、分层图标与同接口判断。保留 #6 所记的“连测匣”名称。#8 的 IDC23 和 MGU 是硬件档案，选择档案不会证明存在 IPv6 路由。
- #9 规划、#10 的 [P0](../final-gate-0.2.8/baseline.md)、[P1–P4](../final-gate-0.2.8/FINAL_REPORT.md) 和 integrations 下各轮补丁保留在历史目录。旧 .691 日志的依据为仓库脱敏记录，未找到私人原件。RFCOMM、本地 mDNS 后的 ENETUNREACH 不足以定位卓易通或 Shizuku，也不能证明会话已授权。
- #10 的 GateLog、LocalMedia、DualStackBench、v6_bench.cpp 分别提供单调时钟与导出、单曲生命周期、租约失效规则和指定网络绑定路径。移除实验请求、ACK、台架输入和测试判分。旧根工程、diagnostics、Android、模拟项目均不进 APP。

## HyperCar 0.1.0.699

冻结 [7cedbc82472d970ce42202c85f46a423f4e27489](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489)。Kotlin 路径相对于 app/src/main/java/io/github/hypercar。ARCHITECTURE、PROTOCOL、SESSION-CONTROL 对应蓝牙、接入、邀请与流状态的边界。

| 上游与依赖 | 本工程 | 范围 |
|---|---|---|
| iap2/Iap2Bluetooth.kt 的 BluetoothAdapter、BluetoothServerSocket、BluetoothSocket、系统配对 | ets/platform/BluetoothTransport.ets | 安全 SPP、配对与入站目标双重核对、分段异步读写、关闭晚到连接。只做被动接入 |
| iap2/Iap2LinkEngine.kt 的输入队列与序号 | native/hypercar-core/src/lib.rs，cpp/bridge.cpp | 检测帧、校验和、纯 SYN、会话描述符、重复协商、写完成后匹配 ACK。终点为链路 ACK |
| iap2/Iap2SenderSession.kt:157–201、1514–1573，Mfi3AccessoryVerifier.kt:58–298 | ets/session/CarSessionCoordinator.ets:64–68 | 上游认证依赖 Java PKIX、BouncyCastle、附件信任链和本轮挑战。无授权身份及鸿蒙验证组件。停在身份识别前，不生成成功 CSM 或接受热点凭据 |
| session/HyperCarRepo.kt:539、2136、4004、4293，Android Service、coroutines | ets/session/CarSessionCoordinator.ets，ets/EntryAbility.ets | 前台单次、取消、超时、手动重连和断开。未接通认证后的控制邀请及引擎启动 |
| net/WifiJoiner.kt、WifiNetworkSpecifier、ConnectivityManager、Network、LinkProperties、SessionSocketLease.kt | ets/platform/WifiLeaseManager.ets，cpp/lease.cpp | Wi-Fi 候选授权、唯一网络、监听失效、按接口与前缀检查直连、绑定和读回。仅本机摘要能从界面到达。TCP 非阻塞打开不代表对端接受 |
| NsdManager、控制邀请 | @ohos.net.mdns.d.ts:58–176、323–373 | 无指定 netId 的注册和发现选项，本轮未接入独立的同接口 mDNS 实现。禁止默认网络广播 |
| core/RustCoreBridge.kt:44–45、162 和 rust-core/src/lib.rs:730–734、1021 起 | cpp/bridge.cpp，native/hypercar-core/src/session.rs | C ABI 链路解析与 N-API 异步网络采样。无 JNI、Android logger。未转交会话 FD，无事件、尺寸和触控回调通路 |
| rust-core/src/pairing.rs、crypto.rs、tlv8.rs、auth_setup.rs:40–67、h264.rs | native/hypercar-core/src | 保留已有配对的 M2 身份与签名、M4、密钥派生和 SAP 证书及本轮签名要求。拒绝不完整或重复 TLV。不启用旧配对迁移及可选 SAP 缺席分支。长期签名委托授权提供方。verify_session 为未实例化的 Rust 泛型，不能据编译结果推断运行时认证可用 |
| Android VirtualDisplay、Surface、MediaCodec、AudioRecord、MediaSession | cpp/media.cpp，ets/media/LocalMedia.ets，ets/pages/Index.ets | ArkUI 本机桌面、花瓣地图跳转、AVPlayer。NDK 编码 Surface 和系统内录生产端已编译。未连接桌面到 Surface、车端媒体 sink 或第三方控制 |
| shizuku/ShizukuTools.kt、IShizukuService、Binder、UserService | ets/privilege/LocalHdc.ets | 公开 API 负责应用内操作。用户授权的 HDC 仅补充接口摘要。无全局注入、虚拟屏提权或系统设置修改。冻结树没有规范提及的独立 shizuku/WifiShellReader.kt，实际相关路径为 net/WifiJoiner.kt:485 和 spike/SpikeShell.kt |

Cargo 只锁定本轮实际编译的子集。标准库、C ABI 和 NDK socket 承担边界操作。本轮未移植完整 Tokio、socket2 RTSP 引擎、audiopus_sys 或固定 oxideav-aac 16b6520c29be09f096959df2ef7e9062c732ac6f 的音频发送链。无 JNI 或 Android 运行时依赖。

## StarPivot

冻结 [e2400995fa936f162b0f5d321e406d4da8d095c5](https://github.com/XiotenStellar67/StarPivot/tree/e2400995fa936f162b0f5d321e406d4da8d095c5)。从 starpivot_common/src/main/ets/common/LocalHdc.ets 取帧、消息、文本和公钥格式。新实现限制为回环、一次授权读取、HUKS 签名、限长和超时。未复制测试 worker、共享凭据、端口发现、HTTP 服务或通用 shell。

Gateway.ets:241、ApiServer.ets:884–910 和 1224、AuthGrants.ets:30、116–141 与两份接口说明共同确定授权边界。独立星枢的 ping、broker 和令牌不能替代 net_read。本工程直接用内置客户端，不使用外部星枢 API。
