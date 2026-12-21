# HarmonyPlay · StarPivot 原生整合执行规范（一次性交付）

## 0. 任务与冻结范围

目标：HUAWEI Pura X Max（HOP-AL00，HarmonyOS 7）→ 用户本人已授权配对的 BMW 无线 CarPlay 车机。制作原生鸿蒙的一体化产品工程（ArkUI + ArkTS + Native/Rust），首次授权后首页一个“连接车机”按钮，正常条件下自动走完整连接流程。产品包含真实画面、经系统许可的音频与地图导航画面、连接/断开、重连、诊断。不是再做探针、离线模拟器或仅本机播放器。用户明确本轮不安排真机、车机、模拟器及新增测试版本；仅完成一次源代码集成、正式工具链编译、签名与打包所必需的静态/构建核对，不宣称功能实测成功。禁止自动合并 main、公开上架、开设随后版本。AppTest 仅在用户授权的既有签名与测试渠道准备上传产物；不擅自变更后台。

冻结基线：
- HarmonyPlay PR #10，92435bb58f54dcd3995f1f075742767b6d7162d6；保留诊断、双栈租约及签名交接；参考 PR #8。
- HyperCar fw867/hypercar，7cedbc82472d970ce42202c85f46a423f4e27489（0.1.0.699），GPL-3.0；继承真实连接机制，已知既有认证不可修改成假通过。若使用更新代码，明确冻结 SHA、逐项解释必要差异，不直接追踪浮动 main。
- StarPivot XiotenStellar67/StarPivot，e2400995fa936f162b0f5d321e406d4da8d095c5，MIT。官网 https://starpivot.shoumen.wang/；README 可能滞后于该源码。读取 LICENSE、starpivot_common/src/main/ets/common/{LocalHdc,Gateway,ApiServer,AuthGrants}.ets、docs/开发者接口文档.md、docs/接口调用.md。最新代码有按能力授权的闸门，不能只按旧版文档假定所有权限开启。
- 用户旧日志 hypercar-log-20261216-191738.txt：HyperCar .691 已有 RFCOMM 连接、iAP2 握手、Wi-Fi 绑定及本地 mDNS，后续 IPv6 link-local 控制端点 ENETUNREACH，未证实远端邀请或 CarPlay 会话。IDC23 以实际硬件档案 BMW ID9 为候选，MGU 正常使用 BMW ID7–ID8.5；不按车机 UI 版本盲选，不把 IPv6 不可达直接归因 Shizuku。先阅读仓库历轮完整日志、补丁、P0–P4 文档。

## 1. 技术结论与总体架构

StarPivot 是本机经用户授权 HDC shell 能力的代理，不提供 Android Binder、Android UserService、Android VirtualDisplay、应用 Surface、AudioRecord 或 CarPlay 认证。其源码明示 shell 非 root，个人签名无法获得 ACCESS_VIRTUAL_SCREEN；卓易通访问宿主 HTTP 存在 NAT/SYN_RECV 风险。单纯把 ShizukuTools.exec(command) 改成 HTTP 请求不仅语义不匹配，也不会修复 IPv6 数据面或创建 Android 虚拟屏。

采用一个原生 APP，主进程使用公开 SDK 完成蓝牙、Wi-Fi、网络 socket、媒体、界面、生命周期；可选集成 StarPivot MIT 的 HDC 客户端，作为受限本机辅助能力。优先直接调用本应用内类型化接口，不创建通用 HTTP 远程 shell、通用代理或跨应用文件/屏幕控制服务。HDC 仅接受用户明确开启开发者模式及设备授权后的只读网络诊断；不用则核心连接仍可按现有公开接口运行。不要复制 StarPivot 现有 token、私钥、签名及测试 worker 保活机制；不使用隐藏测试进程或伪造后台任务来维持应用。

正式传输链由同一原生应用持有，不在卓易通与鸿蒙之间代理车机全部流量。只复用 HyperCar 中在授权会话下可移植且许可清楚的代码。保留认证的每个真实检查，禁止伪造 Apple 身份/证书、设备密钥、认证结果、跳过证书或签名校验、写入第三方私有目录；认证依赖只有原厂/受授权组件支持时才能接通，无合法材料/接口则明确标记 BLOCKED_AUTH_PROVIDER，不能以 TCP 已连或本机预览冒充 CarPlay。Apple CarPlay 应用 SDK 本身不是鸿蒙第三方发送 SDK。

目录建议（在本分支新开发分支内实现）：
- apps/harmonyplay-native/：正式 Stage/ArkUI 应用，复用既有原生工程中可移植模块，单一 AppScope、包名与用户已授权签名保持一致（核实后才沿用）。
- entry/src/main/ets/{ui,session,platform,privilege,media,diagnostics}：UI、协调器、平台组件、StarPivot 能力、媒体、日志。
- entry/src/main/cpp/：N-API 生命周期、线程安全事件回调、socket 与 AVCodec Surface。
- native/hypercar-core/：GPL 上游保留、依赖锁定、平台中立 crate、OHOS 构建目标与 FFI。
- third_party/starpivot/：仅必要 MIT 文件与原始版权声明，记录派生点；不复制全部工具箱/通用 HTTP 端点。
- docs/native-starpivot/{SOURCE_MAP.md,BUILD.md,PERMISSIONS.md,DELIVERY.md,USER_GUIDE_CN.md,LICENSES.md}。

## 2. 执行顺序（Codex 直接执行，不另做方案）

A 源码审计和隔离：读 HyperCar docs/ARCHITECTURE.md、PROTOCOL.md、SESSION-CONTROL.md 及 Kotlin iap2/Iap2Bluetooth.kt、session/HyperCarRepo.kt、net/SessionSocketLease.kt、core/RustCoreBridge.kt、shizuku/ShizukuTools.kt、shizuku/WifiShellReader.kt，列每个 Android 依赖及其鸿蒙替代。将 Binder / UserService 权限分成公开替代、受限授权只读、无替代三类。先核对 Rust Cargo.toml (jni、android_logger、socket2、tokio、audiopus_sys、固定 oxideav-aac 等)；清理 Android 专用链接而不更改协议安全性。以当前合法授权前提为硬门限；缺少授权组件的原生路径必须 fail closed，不写假的实现。不要将公开 GitHub 中可能存在的密钥文件自动带入或作授权凭据，不上传密钥、签名、配对材料。

B 系统能力层：
  interface PrivilegeCapabilities { status(): Promise<CapabilityStatus>; readNetworkSnapshot(): Promise<NetworkSnapshot>; revoke(): Promise<void>; }
  enum GrantState { Unconfigured, PendingUserConsent, Ready, Revoked, Unavailable }
使用 StarPivot 本机 HDC 客户端经用户主动授权；HDC 诊断只读取网络接口与状态，禁止任意 cmd 字符串及改变系统全局网络、IP 转发、防火墙、SELinux、ACL、调试权限。密钥采用 SDK 支持的安全存储，日志不含 token/密钥；未授权/被撤销立即放弃 HDC 辅助路径。HDC 并非 root，也不提升应用自身权限。若用户已另装星枢，可提供可选的仅回环客户端模式（不要求主产品安装第二个软件）：POST JSON /v1/ping（需检查 service 与 broker；broker true 仅代表通道状态），/v1/capabilities，/v1/auth/self（以固定源码实际契约为准），/v1/net/iface（只读，文本解析、网络诊断，不生成连接成功），根据真实返回码处理 401/403/503/504；用户亲自批准 net_read，不能代批、关闭授权闸门或绕过授权；每次一个新连接、Content-Length、Connection: close、串行执行、限长和超时。Token 用户提供并安全存储。禁止 0.0.0.0、LAN 暴露、通用 /v1/shell、解锁、全局输入注入、管理其他应用、绕过安全屏幕。若回环隔离则关闭可选客户端，不扫描网段。不把星枢截图 JPEG/base64 连续请求用作视频流。

C 连接层（真实实现）：
  CarSessionCoordinator.connect(userSelectedCar) -> attemptId
  BluetoothTransport.listen/accept/read/write/close
  WifiLeaseManager.acquire(profile, negotiatedNetwork)/invalidate
  SocketFactory.openTcp/openUdp/bindTiming -> 仅归属当前 lease 的 fd
  MdnsDiscovery.register/discover/resolve/remove
  AuthorizedSessionProvider.start/stop -> 校验本轮真实认证及授权。
- 使用 ConnectivityKit 公开 Bluetooth socket SPP/RFCOMM API（sppListen、sppAccept、sppReadAsync、sppWriteAsync、close，实际版本以 SDK 为准），持有已选择、已完成系统配对的目标；按真实设备标识选择 BMW 档案；正常使用已有开源协议中经授权的握手，拒绝不匹配设备与旧会话。蓝牙可发现/配对必须遵循系统确认，API 不支持则显示系统入口，不伪造成功。
- 原生 Wifi Kit/Network Kit 选择本次会话合法提供的车机热点，保留用户授权提示；基于网卡/网络句柄与事件建立新 generation 租约，车 Wi-Fi 不要求为默认 Internet。reuse PR #10 DualStackBench 与 v6_bench.cpp 的官方 socket 绑定方式，实际通过 OH_NetConn_BindSocket 绑定有效 netId。检查 IPv4 同网路由及 IPv6 本接口 link-local 地址、ifindex、scope_id；使用本轮明确的对端与端口，拒绝默认网络、陈旧端点和随机地址；保持 mDNS、UDP/TCP、时序通道在同一租约，网络变化即时作废。若 SDK mDNS API 无法限定接口，必须使用经支持的同网实现并核实本轮归属；否则停止此阶段。IPv4 仅在当前合法协商/服务给出明确端点时作为分支，不硬编码、猜测或降级认证。
- StarPivot /v1/net/iface 对宿主可见性仅作辅助证据，不能代替绑定 socket 实际读回、路由、远端回执。勿改变系统 IPv6 路由或 NAT 强行通网。手机与车机必须处于同一实际链路租约；不向互联网转发车机流。
- 从 HyperCar 真实 iAP2、Wi-Fi 交接状态机移植 Android 独立部分到 ArkTS/Rust（Kotlin Android BluetoothSocket/Network/Service 不能直接连在 ArkTS）。Rust AirPlay 代码以平台中立 core + OHOS FFI 替换 JNI/Android 日志与回调（保留所有原验证）；对比 RustCoreBridge.kt 的 socketProvider、state、onDisplaySize、onTouchFrame 等职责；FD 明确单所有者，转交或 dup 后关闭原件，Rust 网络任务通过原生 SocketFactory 开同租约 FD。所有 Rust callback 经线程安全事件队列送回 ArkTS，绝不阻塞 UI 避免跨线程直接访问 ArkTS。
- 核对所有认证依赖与安全检查，合法授权会话尚不可用即返回 BLOCKED_AUTH_PROVIDER，并保留真实失败上下文。不得修改 verifyMfiSap 等验证回调为恒 true、不得伪造身份或车机邀请，不增加任何替代认证/自制凭据。

D 媒体层：
  FrameSource.open/onFrame/close; AudioSource.open/onPcm/close; NativeVideoEncoder.configure/requestKeyFrame/close; MediaSink.submitVideo/submitAudio (只允许当前合法会话)。
- 应用自有车载主页布局为独立可绘制状态（大图标、导航/音乐卡片），在本应用控制的 Surface/Canvas/XComponent 中渲染并接 Android 非依赖的编码传输接口；原生硬编 AVCodec H.264 Surface 优先，协商尺寸、帧率、码率，先按 720p/30fps 设计上限（性能目标，不当成实测）。使用时间戳（单调 pts）、编码器参数集/关键帧、有限队列、慢接收丢弃旧画面且保关键帧、必要时请求 IDR，资源释放按 generation。
- 原生地图/音乐真实能力：允许用户打开已经安装的原生导航/音乐应用（使用官方跳转机制与用户确认，不读取私有目录）。若有合法 Maps Kit/服务 SDK 或用户已授权地图凭据，可在自有界面直接呈现真实地图；无凭据不画虚拟路线。实现经系统弹窗明确批准 AVScreenCapture 码流模式，普通/受保护内容由系统控制；使用 OH_AVScreenCapture_StartScreenCaptureWithSurface + OH_VideoEncoder 编码 Surface，或 SDK 真实支持的等效回调路线；用户可选允许的屏幕/窗口源，后台息屏限制按设备系统规则，拒绝屏幕隐私绕过。不能在个人签名下保证独立系统虚拟屏或任意 App 多任务；屏幕镜像仅标记为镜像，不称独立汽车桌面。安全/行车限制以停车为前提，禁止驾驶中操作全屏手机镜像或观看视频。
- AudioCapturer / AVScreenCapture 的经系统许可内录拿 PCM；如果截取音频不可用，提供本应用用户选择的合法本地音频并用系统解码，按真实会话能力协商音频格式，不宣称能捕获所有原生音乐应用，尊重 DRM/应用禁止录制。避免双重播放、时钟漂移、后台伪静音保活。音量/暂停/继续走用户许可的本应用播放或官方 AVSession 控制（系统未许可则不可用）；不接入电话、录音、助手、紧急通话。
- 车机回控仅分发应用自有 UI 的按键/触摸事件，校验坐标映射、generation、消息归属、频率；第三方原生应用仅用官方已授权控制接口，不注入全局点击、不解锁、不代批系统弹窗。媒体不得在 AUTHORIZED_SESSION 之前开始发送。没有可用真实媒体源则停止该功能并保持明确状态。

E 产品与运行时：
- 首次引导：蓝牙/Wi-Fi 开关、必要系统用户授权、选择自有车机、可选系统能力（HDC、录屏/内录），每一步失败用真实系统错误说明；默认禁用可选能力，非强制 HDC 才能打开应用。HDC 成功也不能把 transport 状态强置成功。
- 后续一键：保存用户选车偏好（不是车机秘密）；连接状态进度只展示当前真实阶段。主动连接/重连是可取消异步任务，独立的 attemptId/generation/netId 与合法目标；同一车单会话，停止或换网取消所有协程、listener、mDNS、socket、encoder、音频、权限租约与临时文件。用户主动断开不立刻自动重连；可选用户主动开启近车重连，退避、有界次数，禁止隐形启动或反复弹授权框。只申请实际需要且符合 SDK 和系统长期任务类别的权限，系统拒绝时引导用户保持应用前台。
- 状态机：IDLE -> PERMISSION_CHECK -> WAIT_PAIRED_CAR -> BT_ACCEPTED -> IAP2_REAL_HANDSHAKE -> WIFI_LEASED -> SAME_LINK_ROUTE_READY -> DISCOVERY_OR_INVITE -> AUTHORIZED_SESSION -> MEDIA_READY -> STREAMING. 各阶段需对应真实 API 返回或会话事件；中间阶段失败进入 ERROR(明确错误码)/DISCONNECTING/IDLE；不以单独信令或本机画面做 STREAMING/实车成功。实车屏幕、有声、地图均未验证。HDC_READY 与车连接状态各自独立。
- UI：首页“连接车机/断开”、连接阶段、指定车机、画面来源（自有界面/授权屏幕镜像）、音乐、导航、设置、诊断；不留开发版按钮、占位能力或假数据；不复制 Apple/HyperCar 专有界面，款式原创简洁。折叠屏横竖屏适应。用户首次授权/系统弹框仍需本人处理。
- 诊断：复用 GateLog 并升级持久化受限滚动日志，记录来源 HOST/NATIVE_RUNTIME、attemptId、generation、相对时间、错误码、权限状态、地址族、scope/route 可用性、HDC 状态、真实蓝牙 accept、iAP2、Wi-Fi、mDNS、认证状态、编码首帧、音频 PCM 提交、写帧等；不记录 token、私钥、证书原文、MAC/SSID/PSK、IP、位置、第三方应用内容、音频。手动脱敏导出，默认不自动上传。记录崩溃恢复与失败后资源清理，不产生假的 PASS。将 PR #10 中诊断证据与产品代码统一。

## 3. 构建与完整交付（无额外测试轮）

从规划分支派生 feature/harmonyplay-native-starpivot-product；文件路径若有既有布局冲突，在 SOURCE_MAP 中对齐。先在已安装华为官方工具的 Windows DevEco Studio 环境完成 Rust 对应 OHOS SDK ABI (aarch64，使用官方 NDK sysroot、目标 triple 以该 SDK/rustc 支持为准)、CMake N-API、ArkTS/ArkUI 构建。Cargo.lock 固定依赖，GPL 完整对应源码、MIT 声明、第三方依赖许可证和可复现构建说明随包。签名沿用已确认的本项目授权签名材料，禁止导出、提交密钥或用 StarPivot 签名冒充。所需 SDK/证书/授权缺失停止相应构建，输出准确阻塞，不打包假实现或声称已成功。

只进行完成产品工程不可省略的编译、链接、包结构及签名核对，不开展额外实机/车机联测、模拟器、诊断版、自动提交 AppTest、正式发布或多轮试错；不将历史主机测试结论套用本次。最终一次提交完整源码到 Draft PR（base 此规划分支），给单一原生可签安装 APP/HAP（有合法签名时）、SHA256、精确 Git commit、SDK 编译版本、签名状态、AppTest 既有渠道准备步骤与首次使用说明。若存在合法 CarPlay 认证组件、Bluetooth/权限/媒体 API 的硬阻塞，明确 DELIVERY.md 项目状态 BLOCKED_*，交付已实现部分及原因，不把不完整包标成可用成品。功能状态标记 IMPLEMENTED_NOT_DEVICE_VERIFIED / UNSUPPORTED / BLOCKED；完整可用必须未来有实际证据，本轮不要求用户再跑一轮测试。

## 4. 官方接口参考（Codex 核验当前 SDK 声明并使用）

- HDC： https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/hdc/
- 开发者模式与授权：https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/ide-developer-mode/
- Bluetooth socket：https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/js-apis-bluetooth-socket/
- Native net bind：https://developer.huawei.com/consumer/en/doc/harmonyos-references/capi-net-connection-h
- MDNS：https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-net-mdns/
- Screen capture：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/avscreencapture-c-basic-process/
- Native video encoding：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/video-encoding/
- System audio：https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/audio-recording-system-audio-overview/
- Apple CarPlay：https://developer.apple.com/carplay/（应用与车辆系统授权边界，不能当作鸿蒙发送 SDK）

最终说明：规划基于源码及公开 SDK 文档，未对 StarPivot 或原生 CarPlay 实车测试；“一次性”是一次工程交付目标，不是保证未经实测功能成功。