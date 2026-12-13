# BMW ID8.5 发送端依赖图

2026-12-13 · P0 静态审查。范围是手机发送端、原车 MGU 与已获准的测试设备。结论来自固定源码、仓库标签和上游验证记录。没有从 Android 成功样本推断鸿蒙可用。

**移植切入点是平台传输和独立链路层。** HyperCar 从配对到 Wi-Fi 交接主要在 Kotlin，启动 Rust 后仍须 Kotlin 提供网络绑定、部分验签、Wi-Fi iAP2 事件和媒体。直接编译 rust-core 会同时缺少 Android 运行时与上半段业务。Slipstream 有独立的 iap2-proto，可先评估其分帧和定时器。完整库有额外授权和认证缺口。

## 版本、路径与变更

在已取到的上游仓库分别执行 `git rev-parse HEAD`、`git ls-remote --symref origin HEAD`。以下两项默认分支都是 main，远程 HEAD 与上轮快照相同，此时没有更新的 main 修复可纳入。未审计所有未合并分支。

|源码|固定 SHA|路径前缀|
|---|---|---|
|[HyperCar](https://github.com/fw867/hypercar/tree/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985)|`65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985`|H 为根，K 为 app/src/main/java/io/github/hypercar，R 为 rust-core/src|
|[Slipstream](https://github.com/cfraz89/slipstream/tree/c9e010f846d56b132ae05d422f0dac15134fdeef)|`c9e010f846d56b132ae05d422f0dac15134fdeef`|T 为根，A 为 slipstream-android/app/src/io/github/cfraz89/slipstream，D 为 slipstream-android/src，S 为 libslipstream/src，I 为 iap2-proto/src|

Slipstream 固定源码比 [APK 标签后续比较](https://github.com/cfraz89/slipstream/compare/e9be8cb34e7fc0425847183c97dc8492f1bd8e5b...c9e010f846d56b132ae05d422f0dac15134fdeef) 多 14 个提交。值得对照的有 [Android 蓝牙上下文选择](https://github.com/cfraz89/slipstream/commit/adfcb2732a337ffc52e9059bf6c48d953cade37a) 和 [受限网卡绑定下的 mDNS](https://github.com/cfraz89/slipstream/commit/8195ec9245be134826b0b85a42030d49d6c8527f)。前者提示检查生命周期与设备上下文，后者提示单独验证多网络中的服务归属。鸿蒙不能在网卡选择失败时自动扩大广播范围。最新 [S/airplay.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/airplay.rs#L169-L174) 输出原始设备信息，该行为不引入 Lab。

## 依赖方向

```mermaid
flowchart TD
  profile["K HeadUnitProfile / HyperCarRepo"] --> bt["K Iap2Coordinator / Iap2Bluetooth"]
  bt --> link["K Iap2LinkEngine / Iap2SenderSession"]
  link --> proof["K Mfi3AccessoryVerifier / Java PKIX"]
  link --> wifi["K WifiJoiner / Network"]
  wifi --> ctrl["K CarPlayCtrlAdvertiser / MdnsDiscovery"]
  link --> endp["K AirplayEndpointConnector"]
  ctrl --> endp
  endp --> jni["K RustCoreBridge.nativeStart / JNI"]
  wifi --> sockets["K SocketProvider / bound TCP and UDP"]
  jni --> core["R lib / engine / airplay / rtsp"]
  core --> sockets
  core --> setup["R auth_setup / verify_mfi_sap"]
  setup --> proof
  core <--> tunnel["R wifi_iap2 ↔ K WifiIap2Bridge"]
  media["K SpikeCaster / CarAudioCapture"] --> core
  core --> input["K CarUiCaster / CarTouchFrame"]
  core --> recover["K SessionSocketLease / ReconnectBudget"]
  recover --> profile
```

图表示依赖关系。识别与认证的先后按车机控制版本和重入状态决定。蓝牙接受、Wi-Fi 入网、服务注册、收到本轮邀请、AirPlay 成功、获得屏幕资源是独立事实。MGU 使用当轮控制邀请或有效 iAP2 端点作激活依据，不能依靠记忆的端口推断车机就绪，见 [K/session/HyperCarRepo.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L7184-L7206)。ID6 与 IDC23 的档案不可替用。

## 逐模块决策

下表“原生”表示拟议的本地库需求，未指示实际安装结果。K、R 的许可统一为 **G**（[H/LICENSE](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/LICENSE)，GPL v3 文本）。仅独立实现接口和观察事实。若将其实现纳入衍生程序，须先确定许可兼容性、保留声明并履行对应源码等义务。外部授权栏与开源许可分别判断。

|模块及固定源码证据|直接依赖和耦合|复用决定、原生需求、外部条件|鸿蒙候选及最小验证|
|---|---|---|---|
|档案与编排 · [K/headunit/HeadUnitProfile.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/headunit/HeadUnitProfile.kt#L183-L207)、[K/session/HyperCarRepo.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L1889-L1898)|BMW_ID85 关闭常规主动拨回，保留已有音频配置，等待激活。Repo 持有协程、Android Context、网络和回调代次|G，独立重写策略，无原生库，无额外材料|ArkTS 状态机和单调时钟。缺本轮邀请或端点时不得进入会话，复测旧代事件不能激活新连接|
|经典蓝牙 · [K/iap2/Iap2Bluetooth.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2Bluetooth.kt#L475-L526)、[K/iap2/RfcommTransport.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/RfcommTransport.kt)|BluetoothAdapter、服务登记、BluetoothServerSocket.accept、定时执行器和输出流|G，重写，无原生库，需用户蓝牙授权和本人测试设备|bluetooth.socket.sppListen / sppAccept / getDeviceId / sppClose*。先本机注册及重开，再用授权对端验证拒绝非目标、晚回调释放和后台停止|
|iAP2 链路和控制 · [K/iap2/Iap2LinkEngine.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2LinkEngine.kt#L34-L88)、[K/iap2/Iap2Coordinator.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2Coordinator.kt#L159-L164)、[K/iap2/Iap2SenderSession.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L341-L398)|字节流、序号、窗口和超时，加上 JVM 线程、识别与附件业务。只有链路局部易于隔离|G，参考边界。可纯 ArkTS，若选下述 I 则须 Rust。对接前确认协议使用范围|sppReadAsync / sppWriteAsync 接字节适配器，使用合成分片、粘包、重复帧、取消及时间推进，确认无证据时停在认证之前|
|配件验证 · [K/iap2/Mfi3AccessoryVerifier.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Mfi3AccessoryVerifier.kt#L45-L63)、[R/auth_setup.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/auth_setup.rs#L61-L66)|Java X.509 / PKIX、受信根、校验规则、JNI 异步回调|G，禁止直接照搬信任材料。需明确许可与信任来源，原生实现视算法支持而定|cert.X509CertChain.validate、cryptoFramework.createVerify。先以合成测试向量核验拒绝路径，详见 [认证边界](AUTH_FEASIBILITY.md)|
|Wi-Fi 交接 · [K/net/WifiJoiner.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/net/WifiJoiner.kt#L4-L59)、[K/session/HyperCarRepo.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L6529-L6602)|ConnectivityManager、NetworkCallback、WifiNetworkSpecifier、可选 Shizuku、按 Network 绑定并移交 FD|G，重写网络策略，先无原生库。需用户确认入网及合法交接结果|wifiManager.addCandidateConfig / connectToCandidateConfigWithUserAction、NetHandle.bindSocket。用自有隔离 WLAN 和蜂窝测试双路，未确认归属时不建立车网连接，不改变系统默认网络|
|服务与邀请 · [K/net/CarPlayCtrlAdvertiser.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/net/CarPlayCtrlAdvertiser.kt#L67-L100)、[K/net/MdnsDiscovery.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/net/MdnsDiscovery.kt)、[K/session/AirplayEndpointConnector.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/AirplayEndpointConnector.kt#L13-L79)|NsdManager、网络限定组播、TCP 监听、邀请代次、端点来源及互斥移交|G，重写。先无原生库，普通网络权限，实车需已授权会话|net.mdns.addLocalService / createDiscoveryService、TCPServer。自有测试服务验证发现、取消、换网撤销旧注册、重复调用幂等。不能限制网卡则保持阻塞|
|会话 · [R/engine.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/engine.rs#L295)、[R/airplay.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/airplay.rs#L20-L26)、[R/pairing.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/pairing.rs#L20-L25)、[R/rtsp.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/rtsp.rs)|Tokio、控制通道、密钥状态、定时、资源协商和平台 SocketProvider。Wi-Fi iAP2 另有双向桥|G，不能直接链接，若移植须原生库、协议授权及合法信任链|先用独立模拟传输验证关闭、乱序回调和网络代次。真实验证须有本轮邀请或合法端点、对端认证和会话协商成功，拒绝误报|
|视频 · [K/spike/SpikeCaster.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/spike/SpikeCaster.kt#L22-L49)、[R/screen.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/screen.rs#L32-L41)、[R/video_queue.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/video_queue.rs)|Android MediaCodec / Surface、编码帧、时间戳、Tokio 写入与流量控制|G，平台重写，优先原生编码，需设备能力及车机协商|OH_VideoEncoder_GetSurface / NativeWindow。离车仅测自绘色块编码和有界队列。会话、屏幕授权及车机首帧另验|
|音频 · [K/carui/CarAudioCapture.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/carui/CarAudioCapture.kt#L286)、[R/audio_out.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/audio_out.rs#L28-L37)、[R/audio_out/aac_worker.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/audio_out/aac_worker.rs)|Android 采样、JNI PCM、重采样、时钟、网络及编码依赖|G，重写源，编码可需原生库。仅自生测试音，无麦克风权限需求。编码依赖和分发许可另核|自生成低音量左右声道 PCM，AudioRenderer 只验证本机。按协商格式测缓冲、欠载和停止，车机出声另验|
|反向输入 · [K/core/RustCoreBridge.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/core/RustCoreBridge.kt#L106)、[K/carui/CarUiCaster.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/carui/CarUiCaster.kt#L757)、[K/carui/CarTouchFrame.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/carui/CarTouchFrame.kt#L28-L101)|引擎代次、屏幕资源授予、画布区域、Android MotionEvent|G，重写映射，无需全局注入或原生库|ArkUI 应用内模型。合成四角、旋转、越界及过期代次，本地只记坐标区间和耗时。真车再验返回事件|
|重连和释放 · [K/session/ReconnectBudget.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/ReconnectBudget.kt#L17-L70)、[K/net/SessionSocketLease.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/net/SessionSocketLease.kt#L26-L75)、[K/session/BmwWifiRejoin.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/BmwWifiRejoin.kt)|单调时间、网络归属、RFCOMM 生命周期、活动回包、重试预算|G，重写，无原生库，沿用前台授权|UIAbility 生命周期、network 回调。测蓝牙交接中断与已建立网络断开两条不同路径，后台停止、限次、不得自动替换目标|

### Kotlin 与 Rust 的所有权

1. [K/core/RustCoreBridge.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/core/RustCoreBridge.kt#L25-L43)、[K/session/HyperCarRepo.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/HyperCarRepo.kt#L482) 把已连接控制 FD 和后续套接字提供器交给 Rust。[R/lib.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/lib.rs#L996-L1037) 通过 from_raw_fd 取得所有权。后续 TCP / UDP 需要 Kotlin 指定网络，计时 FD 保留 Rust 所有权。鸿蒙 getSocketFd 的数字不能按 Android detachFd 语义擅自二次托管。
2. [R/lib.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/lib.rs#L715-L721) 仍通过 JNI 调用 Kotlin 验签。[R/wifi_iap2.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/wifi_iap2.rs#L418-L421) 将隧道可写与认证分开。[K/iap2/WifiIap2Bridge.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/WifiIap2Bridge.kt#L40-L69) 消费事件并在第 376 行回送数据。不能将其中一个方向编译通过视为控制面完整。
3. [H/rust-core/Cargo.toml](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/Cargo.toml) 是 cdylib，存在 jni、android_logger、Tokio、socket2、静态 audiopus_sys 和固定 Git 音频依赖。检查 Unix FD、日志、线程、原生编解码器、链接符号和许可证后才能决定拆取范围。当前不把它作为可直接交付的 OHOS 库。

## Slipstream 逐层对照

**M** 指 [T/Cargo.toml](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/Cargo.toml) 的 MIT 或 Apache-2.0 双选，但不覆盖外部库或 APK。**C** 指 [T/libslipstream/Cargo.toml](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/Cargo.toml) 和 [T/Cargo.lock](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/Cargo.lock#L585) 中 cfraz89/catplay 的 [锁定提交](https://github.com/cfraz89/catplay/tree/bdc2e9f1bd502455287e4aba44a74c929c648461)。经 GitHub 完整递归树查询，692 项、未截断，找到的许可文件限汇编子目录，未见根许可。不能用 catplay-labs 的其他快照替代此版本，也不据此断言版权状态。未获可核对授权前排除该依赖。下表只对独立 M 层考虑复用。

|层和证据|直接依赖及平台耦合|许可、原生库、鸿蒙最小验证|
|---|---|---|
|编排、蓝牙及恢复 · [A/Session.kt](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/src/io/github/cfraz89/slipstream/Session.kt#L46-L83)、[A/Bluetooth.kt](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/src/io/github/cfraz89/slipstream/Bluetooth.kt#L185-L191)、[A/SlipstreamService.kt](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/src/io/github/cfraz89/slipstream/SlipstreamService.kt#L216-L254)、[D/session.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/src/session.rs#L127-L129)|Android 蓝牙套接字转接 UnixStream，服务通知和手动重试，端点重试有预算。未见等同 BMW_ID85 的专用档案|M，整库含 C。只参考生命周期，无需原生。测试 ArkTS 取消和蓝牙授权，不套用通用重试参数|
|独立链路 · [T/iap2-proto/Cargo.toml](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/iap2-proto/Cargo.toml)、[I/packet.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/iap2-proto/src/packet.rs#L13-L23)、[I/link.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/iap2-proto/src/link.rs#L105-L175)|deku 编解码、Tokio 定时器与流。该子包直接依赖不含 C，但工作区其他成员会引入 C|M，条件复用需独立依赖闭包及 Rust 原生库。先离线比较合成包和重传计时，禁止带入实车数据|
|识别和认证 · [S/carplay_init.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/carplay_init.rs#L320-L358)|依赖 iap2-proto、Tokio、控制消息。未见此路径完整校验签名及证书链|M，禁止复用此判断。按获准的验证策略独立开发，测试不受信证书必须失败|
|Wi-Fi 交接、发现 · [A/AccessoryWifi.kt](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/src/io/github/cfraz89/slipstream/AccessoryWifi.kt#L4-L28)、[D/session.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/src/session.rs#L209-L262)、[S/carplay_ctrl.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/carplay_ctrl.rs#L4-L23)|Android 网络请求、平台回调和会话就绪并行。控制服务依赖 C|M + C，重写，先不用原生。测试网络和控制就绪顺序交换，未经授权不启动实际交接|
|会话和隧道 · [S/airplay.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/airplay.rs#L9-L30)、[S/iap2_tunnel.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/iap2_tunnel.rs#L7-L15)|外部发送器、持久化配对、Tokio 双工流与事件通道|M + C，需要原生库和合法配对依赖，暂不集成。仅模拟背压和关闭|
|视频、音频和输入 · [A/ScreenStream.kt](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/src/io/github/cfraz89/slipstream/ScreenStream.kt#L153)、[S/airplay.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/airplay.rs#L242-L246)、[A/Session.kt](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/src/io/github/cfraz89/slipstream/Session.kt#L173-L205)|Android 编码器、屏幕通道和触点回调。该发送路径未提供可认定 MGU 音频成功的证据|M + C，平台改写。按上表分别进行硬编码、测试音和应用内触控验证，不引入全局输入能力|

下一步见 [认证边界和最小移植实验](AUTH_FEASIBILITY.md) 与 [Android 对照](ANDROID_CONTROL.md)。
