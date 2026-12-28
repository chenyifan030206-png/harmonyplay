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
| iap2/Iap2Bluetooth.kt 的 BluetoothAdapter、BluetoothServerSocket、BluetoothSocket、系统配对 | ets/platform/BluetoothTransport.ets | 安全 SPP、配对与入站目标双重核对、分片接收、按帧异步写入、关闭晚到连接。只做被动接入 |
| iap2/Iap2LinkEngine.kt 的输入队列与序号 | native/hypercar-core/src/lib.rs，cpp/bridge.cpp | 检测帧、校验和、纯 SYN、会话描述符、重复协商、写完成后匹配 ACK。终点为链路 ACK |
| Iap2SenderSession.kt、WifiIap2Protocol.kt、Mfi3AccessoryVerifier.kt | ets/platform/BluetoothTransport.ets、native/hypercar-core/src/accessory.rs、session.rs | 真实 SPP 读写、有界队列和认证接口。由 engine.rs、iap.rs、certificate.rs 和 cpp/identity.cpp 实现附件校验、热点交接与控制器签名，见[认证复核](AUTH_AUDIT.md) |
| HyperCarRepo.kt、Android Service、coroutines | ets/session/CarSessionCoordinator.ets、ets/EntryAbility.ets、runtime.rs | 前台单次、取消、超时、手动重连。按代次和目标核对交接，候选网络由用户确认。Rust 工作线程不访问 ArkTS，界面轮询有界队列，丢弃迟到按键 |
| WifiJoiner.kt、SessionSocketLease.kt、Network | ets/platform/WifiLeaseManager.ets、cpp/lease.cpp、runtime.rs | 当前唯一车 Wi-Fi、变化作废、netId 绑定、单一可直连源地址、IPv6 scope 和连接端点读回。成功打开的 FD 只交给一个 Rust 所有者，关闭由 Drop 负责 |
| CarPlayCtrlAdvertiser.kt、CtrlHttpHead.kt、NsdManager | cpp/lease.cpp、mdns.rs | SDK ArkTS mDNS 入口没有限定 netId 的选项。使用指定网络的 5353 UDP 和接口组播。校验入接口、跳数 255、来源、时效与接收端 ID。注册、应答、撤销 _carplay-ctrl._tcp，解析 _airplay._tcp 的 PTR、SRV、TXT、A/AAAA。明确 iAP2 地址及端口可直接使用。普通路径缺地址时先核实 HTTP 邀请。303 的已验签 5703 路径允许限定来源的 DNS-SD 发现，详见认证核查 |
| RustCoreBridge.kt、pairing.rs、auth_setup.rs、crypto.rs、tlv8.rs | cpp/bridge.cpp、session.rs、rtsp.rs | 首次通过 srp6a.rs 及 Pair-Setup 注册，重连核对已保存绑定。验证 M2 和 M4 后在同一控制连接切换加密，再验证 SAP。拒绝自动替换绑定 |
| airplay.rs、rtsp.rs、rtsp_uri.rs、wifi_iap2.rs、modes.rs、bplist.rs | rtsp.rs、wire.rs、modes.rs、bplist.rs | 有界 RTSP 分帧、CSeq、Session、双向命令、独立事件密钥、iAPSendMessage 消息与回执、SETUP、/info、RECORD、资源状态、反馈及有效租约上的尽力 TEARDOWN。归属丢失即结束，需重新连接 |
| screen.rs、h264.rs、audio_out.rs、audio_formats.rs、timing.rs | streams.rs、wire.rs、h264.rs、audio_formats.rs | H.264 参数集和 IDR、128 字节帧头、按帧加密及部分写恢复。仅协商 type 100 PCM 48 kHz 双声道，每包 352 帧，RTP 加密、D4 同步、D2/D3 对时。未支持 AAC、Opus、电话、麦克风或副屏 |
| Android VirtualDisplay、MediaCodec、AudioRecord、MediaSession | cpp/dashboard.cpp、media.cpp、ets/media/LocalMedia.ets、ets/pages/Index.ets | EGL 绘制真实时钟、焦点、播放与停止卡片，或系统批准的屏幕/窗口接编码 Surface。可选系统内录。手机端提供花瓣地图跳转与 AVPlayer 单曲 |
| consumer_hid.rs、airplay.rs 事件分派 | hid.rs、rtsp.rs、runtime.rs、LocalMedia.ets | 根据主屏绑定与 HID 描述符解析设备、报告、坐标、触控板和旋钮。仅处理本应用的焦点、播放、暂停、停止。限制重复按键与排队时长，镜像关闭回控 |
| shizuku/ShizukuTools.kt、IShizukuService、Binder、UserService | ets/privilege/LocalHdc.ets | 公开 API 负责应用内操作。用户授权的 HDC 仅补充接口摘要。无全局注入、虚拟屏提权或系统设置修改。冻结树没有规范提及的独立 shizuku/WifiShellReader.kt，实际相关路径为 net/WifiJoiner.kt:485 和 spike/SpikeShell.kt |

上表中的 Rust 文件均位于 native/hypercar-core/src。认证及授权后的会话路径已编译，未做运行验证。Cargo 只锁定本轮实际编译的子集。标准库、C ABI 和 NDK socket 承担边界操作。本轮未移植完整 Tokio、socket2 RTSP 引擎、audiopus_sys 或固定 oxideav-aac 16b6520c29be09f096959df2ef7e9062c732ac6f 的音频发送链。无 JNI 或 Android 运行时依赖。

## StarPivot

冻结 [e2400995fa936f162b0f5d321e406d4da8d095c5](https://github.com/XiotenStellar67/StarPivot/tree/e2400995fa936f162b0f5d321e406d4da8d095c5)。从 starpivot_common/src/main/ets/common/LocalHdc.ets 取帧、消息、文本和公钥格式。新实现限制为回环、一次授权读取、HUKS 签名、限长和超时。未复制测试 worker、共享凭据、端口发现、HTTP 服务或通用 shell。

Gateway.ets:241、ApiServer.ets:884–910 和 1224、AuthGrants.ets:30、116–141 与两份接口说明共同确定授权边界。独立星枢的 ping、broker 和令牌不能替代 net_read。本工程直接用内置客户端，不使用外部星枢 API。

## 手机端首次配置与重连

[PhoneIdentity.ets](../../apps/harmonyplay-native/entry/src/main/ets/platform/PhoneIdentity.ets) 使用系统单图选择器和 CoreVisionKit，按蓝牙地址标签及相邻字段提取地址。当前 SDK 26.0.1.130 的公开 @ohos.bluetooth.connection 提供本机名称和远端配对标识，未找到普通应用直接读取本机经典蓝牙地址的接口。HDC 仅用于网络只读诊断。

[Index.ets](../../apps/harmonyplay-native/entry/src/main/ets/pages/Index.ets) 按 engine.rs 的目标摘要查找绑定文件，仅用于显示首次连接或重连按钮。实际连接仍由 CarSessionCoordinator 核对系统配对、等待目标 RFCOMM 接入，由 engine.rs 检查绑定签名和上下文。

## 303 补充

Iap2LinkEngine.kt 的超时、接收窗口与重启逻辑对应 lib.rs、iap.rs。Iap2SenderSession.kt 的 maintainLink、pokeWhileWaiting、重新识别及晚到凭据分支对应 engine.rs、accessory.rs、BluetoothTransport.ets。Iap2EaSessions.kt、Iap2NowPlaying.kt、RouteGuidanceSession.kt 中与本应用能力相符的订阅处理在 bt_business.rs。lease.cpp、mdns.rs 和 runtime.rs 的 Evidence 负责将 5703 发现与晚到 4301 约束到同一会话。详见[核查记录](AUTH_AUDIT.md#303-链路恢复和持续会话)。

## 304 补充

见 [IDC23 调用顺序与固定版本行号](IDC23_303_AUDIT_CN.md)。screen_resource.rs、screen_session.rs 和 airplay.rs 的 ID9 顺序对应 rtsp.rs、modes.rs、hid.rs。wifi_iap2.rs 和 rtsp.rs 的分通道组帧与独立应答对应 iap.rs、engine.rs、session.rs、rtsp.rs。鸿蒙适配涉及 WifiLeaseManager.ets、CarSessionCoordinator.ets、GateLog.ets、runtime.rs、media.cpp 和 streams.rs。

## 305 补充

Iap2Bluetooth.kt 的入站优先、出站服务与会话互斥对应 BluetoothTransport.ets。srp6a.rs 和 pairing.rs 的首次注册对应 srp6a.rs 与 session.rs。见[日志和协议核对](AUTH_AUDIT.md#305-首读与自动注册)。
