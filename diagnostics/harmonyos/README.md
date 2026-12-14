# HarmonyPlay 0.2.0 | 鸿蒙原生诊断

**交付状态：BUILD_BLOCKED。** 这是独立 Stage 源码，不是可安装的 HAP。云端未取得完整 DevEco 26.0.1 工具链，不具备真机、卓易通或 BMW 车机测试证据。未替换原有工程和上传队列。包名 `com.chenyifan.harmonyplay.nativeprobe`，不覆盖早期模拟版。

## 构建及安装

1. 在配有 HarmonyOS 26.0.1 SDK 的 DevEco Studio 中打开本目录，等待项目同步。或安装匹配的 DevEco CLI、JDK 后，先执行 `bash tools/cloud-build.sh doctor`，再执行 `bash tools/cloud-build.sh build`。可用 `DEVECO_CLI` 指向 CLI 根目录。默认配置是无签名的 Debug 构建。
2. 真机安装须在自己的开发环境里使用对应账号和该包名的设备调试签名。在 DevEco Studio 的 **Project Structure → Signing Configs** 中配置，按手机授权提示完成 USB 调试授权；电脑端用 `hdc list targets` 确认目标，再在 IDE 点击 Run。不要将签名文件、账号信息或目标 ID 提交到仓库。HDC 不提供 Android ADB 配对或 Shizuku Binder。
3. 无需安装 Shizuku。仅在离车或驻车情况下使用。先点“授权并读取蓝牙状态”，再点“查询 Wi-Fi 并测试本机收发”。蓝牙只读取当前开关和扫描模式，不改变可发现窗口。Wi-Fi 只判断应用可见承载，UDP 必须在本机同一临时端口收到完整标记。无授权对端，不测试 RFCOMM。
4. 触碰彩条，观察坐标、帧编号、绘制调用率，试用暂停/继续。调低音量后点“播放短提示音”；麦克风可选，授权后仅检查约半秒的非空回调，未检查听觉质量。回到桌面后重新打开，观察前、后台回调计数。应用不保活，不保存音频、触摸轨迹或设备清单。
5. 按实际运行环境选“模拟器”或“真机”预览。环境由操作者声明，不是独立真机鉴定。可手动复制闭合摘要；本独立诊断包没有 GitHub 凭据或上传按钮。与仓库 [ReportGate](../../experiments/harmonyplay-v0.2/bridge/ReportGate.ts) 共用 schema 1，14 项结果中 OBSERVED 表示对应 API 得到回执，不判定开关或连接状态。蓝牙与网络的具体状态仅显示在本机。8 个车机阶段始终 UNTESTED。不要将手机回环或本地彩条当成车机链路。

## 编码能力

默认纯 ArkTS 包只检查 CodecBase 系统能力，不判定硬件支持。安装了匹配 Native SDK 后，可执行 `node tools/codec-variant.mjs` 单独生成无签名的 `dist/native-codec` 工程，再从该目录按上面步骤编译。该脚本拒绝覆盖已有输出。可选版用 [OH_AVCodec_GetCapabilityByCategory](https://developer.huawei.com/consumer/en/doc/harmonyos-references/capi-native-avcapability-h/) 指定硬件 AVC 编码器，检查硬件标记及 1280×720/30 支持声明。两版本使用同一包名，择一安装。**两者都未输入帧或验证编码输出**，故 HARDWARE_ENCODER 仍为 UNTESTED。

## 验证与公开接口依据

- 在本目录用 Node 24 执行 `node --experimental-transform-types --test tests/*.mjs`。10 项主机测试通过，覆盖配置、权限、可发现状态、UDP 数据匹配、提示音生成、摘要及错误归因。另核对模拟器空白摘要可通过仓库 ReportGate。可选版工程生成已检查，未编译。
- 对照 [OpenHarmony 接口声明 8a86234](https://github.com/openharmony/interface_sdk-js/tree/8a86234f0d542e5062e24e948652f5a484d90904/api) 的动态 API 类型，使用临时 TypeScript 5.9.3 检查非 UI 探针。检查中对 SDK 的 int 等类型和 Kit 入口做本地别名，跳过声明内部校验，非 ArkTS 编译。关键位置：`@ohos.bluetooth.access` getState L153，`@ohos.bluetooth.connection` getBluetoothScanMode L643、ScanMode L1731，`@ohos.net.connection` getAllNets L236、getNetCapabilities L362，`@ohos.net.socket` bind L572、getLocalAddress L589、send L644、message L755，`@ohos.multimedia.audio` writeData L12005、readData L13323，`@ohos.deviceInfo` abiList L267、sdkApiVersion L393、distributionOSVersion L539。
- [官方 HDC 文档](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/hdc/) · [官方蓝牙 Socket API](https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-bluetooth-socket/)。本工具不请求系统签名权限，不读取调试端口，不把 HDC 授权解释成 Android Shell 权限。

**English quick start:** Open this folder in DevEco Studio with the matching SDK, configure device debug signing locally, authorize USB debugging, select the target and run. Park first. Check Bluetooth and Wi-Fi/UDP, tap the bars, play the short quiet tone and optionally grant microphone permission. Go Home and return. Select the actual execution environment for a local, copyable summary. Never infer a BMW session, an encoded video frame or working Shizuku from these observations.
