# 上游源码审查 · 2026-12-13

六个仓库均通过 Git 取到源码。下面是实际检查的默认分支快照及末次提交日期。维护判断仅反映提交活动。实车与真机证据来自上游自述，未独立复测。“未见”限于所读 README、验证记录和相关源码。未下载认证包、提取密钥或合入第三方实现。

|仓库及源码|完整提交|日期|角色与工具链|
|---|---|---|---|
|[fw867/hypercar](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/README.md)|`65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985`|12-13|Android 发送端，Kotlin / Gradle，Rust / Cargo / JNI|
|[Tedfaraday/DiPlay-Harmony](https://github.com/Tedfaraday/DiPlay-Harmony/blob/0790e20dd6c894a3fadc3aafd3b629dca779f2f4/README.md)|`0790e20dd6c894a3fadc3aafd3b629dca779f2f4`|10-25|HarmonyOS 接收端，ArkTS / Hvigor，C++ / CMake|
|[cfraz89/slipstream](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/README.md)|`c9e010f846d56b132ae05d422f0dac15134fdeef`|12-13|Android、Linux 发送端，Rust / Cargo，Android Gradle、Just|
|[ezn24/DroidCar](https://github.com/ezn24/DroidCar/blob/ef1ebb286d87603f38da951320810f29e75e50e5/README.md)|`ef1ebb286d87603f38da951320810f29e75e50e5`|12-13|Android 发送端兼协议适配，Kotlin / Gradle|
|[catplay-labs/catplay](https://github.com/catplay-labs/catplay/blob/f348f3d1ef6976896cff1c09c80de96c2dcc1cbb/README.md)|`f348f3d1ef6976896cff1c09c80de96c2dcc1cbb`|12-12|Linux 收发双角色及桥接，Rust / Cargo workspace|
|[f-io/LIVI](https://github.com/f-io/LIVI/blob/35223bff6ac9e6da2372e6eaa512fd3b87be95b0/README.md)|`35223bff6ac9e6da2372e6eaa512fd3b87be95b0`|12-10|车机接收端，Rust / Cargo、Slint，含平台包装|

## BMW MGU 的证据与边界

[HyperCar 验证记录](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/docs/VALIDATION.md)第 8、21 行给出 ID7–8.5 音画反馈和 ID8.5 复用配对的单车回连。另有蓝牙断开后反复注册 mDNS 的故障。软件复验仅确认普通局域网保留监听并应答邀请。不能推定所有 MGU 首配或 HarmonyOS 成功。

1. [HeadUnitProfile.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/headunit/HeadUnitProfile.kt) BMW_ID85 将 MGU-55、86 与 NBT Evo、IDC23 分开。MGU 禁止常规主动拨回，不主动拆除其他蓝牙 profile。[Iap2Bluetooth.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2Bluetooth.kt) 区分手机监听和配件服务。Lab 重写为安全 RFCOMM 服务端，已配对目标由用户选定，接入后检查系统返回的对端和连接状态。不探测其他车辆，不发认证数据。
2. [Iap2SenderSession.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt) 描述识别、认证、状态通告和 EA、热点交接及端点更新。不同固件不保证逐条返回。缺少获准的会话实现、信任来源及授权边界核实，Lab 在 AUTH 返回 UNAVAILABLE 并释放句柄。认证失败与无实现分别诊断。不能断言发送端一定需要何种专有硬件。
3. MGU 提供局域网，手机加入。[CarPlayCtrlAdvertiser.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/net/CarPlayCtrlAdvertiser.kt) 在当轮目标网络公布控制服务，区分已监听、TCP 接入、邀请和确认。手机需在本轮有效邀请或 iAP2 端点基础上寻找接收端，后续才可发起 AirPlay 会话。避免跨网络复用发现结果和重复发布。蓝牙连接与 Wi-Fi 邀请是两件事。阶段栏是诊断分类，尚无实际交接、注册或媒体成功事件。
4. [rust-core/Cargo.toml](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/Cargo.toml) 与 [rust-core/src/airplay.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/airplay.rs) 显示核心依赖 Tokio、JNI、Android 日志、系统音频库和固定第三方编解码依赖。主机 Kotlin 层仍负责配对、连接编排及网络。先用 ArkTS 实现可独立验证的 Lab。获准并解决许可后再评估 Rust 可移植部分的 C ABI 隔离及 C++ N-API / NativeWindow 桥。当前无 Rust、NDK 或 GPL 链接。

## 其余项目的适用范围

|项目|验证和局限|处理决策|
|---|---|---|
|DiPlay-Harmony|维护者记录 MatePad mini / HarmonyOS 7 配合 iPhone，前台画面、触控和重连，音频未通。未见宝马发送验证。|[LabController](https://github.com/Tedfaraday/DiPlay-Harmony/blob/0790e20dd6c894a3fadc3aafd3b629dca779f2f4/entry/src/main/ets/lab/LabController.ets) 主动连接、热点、TCP/UDP 清理与 [解码桥](https://github.com/Tedfaraday/DiPlay-Harmony/blob/0790e20dd6c894a3fadc3aafd3b629dca779f2f4/entry/src/main/cpp/video_bridge.cpp) 提供生命周期经验。重写监听和释放。热点角色、解码器、认证资源均不移植。|
|slipstream|CFMOTO 场景，近期重心为 Android，未见 ID8.5 或鸿蒙真机证据。|[控制层](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/carplay_ctrl.rs)、[蓝牙分层](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/bluetooth.rs) 可作为未来封装评估对象。先审计依赖及平台传输差异。|
|DroidCar|README 的 BMW 118i F20 是 iDrive 6。配对与回连经验不能证明 MGU 可用，未见鸿蒙验证。|参考 [连接器](https://github.com/ezn24/DroidCar/blob/ef1ebb286d87603f38da951320810f29e75e50e5/app/src/main/java/io/github/ezn24/droidcar/net/WifiCarPlayConnector.kt) 的职责划分。Android 网络和服务不移植。|
|catplay|只见 iOS 26+ 兼容说明，GPS / 曲目同步不完整，反复重连可使邀请失效。未见宝马或鸿蒙验证。|[workspace](https://github.com/catplay-labs/catplay/blob/f348f3d1ef6976896cff1c09c80de96c2dcc1cbb/Cargo.toml) 可比较角色边界。根目录未见明确授权，拒绝复用实现。|
|LIVI|原生车机侧热点、蓝牙和有线功能依赖主机及无线硬件，未见鸿蒙发送或宝马验证。|[原生工作区](https://github.com/f-io/LIVI/blob/35223bff6ac9e6da2372e6eaa512fd3b87be95b0/native/Cargo.toml) 仅作接收端时序对照，不能把车机热点逻辑移给手机。|

## 许可证处置

- [HyperCar](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/LICENSE)、[DiPlay-Harmony](https://github.com/Tedfaraday/DiPlay-Harmony/blob/0790e20dd6c894a3fadc3aafd3b629dca779f2f4/LICENSE)、[DroidCar](https://github.com/ezn24/DroidCar/blob/ef1ebb286d87603f38da951320810f29e75e50e5/LICENSE) 均提供 GPL v3 文本。若形成并分发受 GPL 覆盖的衍生作品，需保留版权、许可、修改声明、适用 NOTICE，按相应 GPL 条款提供完整对应源代码及构建信息，适用时提供安装信息。先复核逐文件版本与依赖，不能直接套用本仓库的权利保留说明。
- [LIVI NOTICE](https://github.com/f-io/LIVI/blob/35223bff6ac9e6da2372e6eaa512fd3b87be95b0/NOTICE) 和 README 声明 GPL-3.0-or-later，并要求保留指定署名。[slipstream 工作区](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/Cargo.toml) 为 MIT 或 Apache-2.0，选用时保留相应授权和声明。其 APK 含 AGPL 组件，不能推及整个安装包为宽松许可。
- 以上结论用于工程筛选。协议事实与平台 API 按公开说明独立实现，未授权资源不入库。
