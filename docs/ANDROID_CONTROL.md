# Android 同车对照计划

目的为区分车机条件、Android 专属平台能力和 HarmonyPlay 的实现缺口。正式产品仍为原生 HAP。本轮只核对来源、版本、代码与上游自报的验证范围，没有下载、构建、安装或运行 Android APK。无需现在购置硬件。

## 版本固定与获取

2026-12-13 查询 GitHub 发布资产和实际 Git 标签指向。下列 SHA-256 取自发布方 GitHub Release 的 asset.digest，**未经本机重新计算**。后续仅在用途及使用权确认后从维护者仓库获取，安装前比对完整 SHA-256、来源与发布者签名。资产散列不代表签名者身份或协议授权。禁止使用第三方改包、共享开发证书或绕开系统安全检查。

|对照|代码、标签和发布来源|发布资产与 SHA-256|
|---|---|---|
|主对照 HyperCar|[v0.1.0.689](https://github.com/fw867/hypercar/releases/tag/v0.1.0.689)，标签与审查提交均为 `65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985`|HyperCar-0.1.0.689-release.apk，12,907,658 字节，`10deec676cc03f7209836b29ceb91ed43d449ebe33e51a0ce4494422992ac098`|
|可选源码对照 Slipstream|[slipstream-v0.8.1](https://github.com/cfraz89/slipstream/releases/tag/slipstream-v0.8.1) 指向 `e9be8cb34e7fc0425847183c97dc8492f1bd8e5b`。审查的 main 为 `c9e010f846d56b132ae05d422f0dac15134fdeef`，比标签多 14 个提交|Slipstream.apk，37,069,161 字节，`2244a599bcb015b56875c18640c63259870245bcc15109b8870f13ce56e30cb2`|

核实方式为 GitHub Releases 的 [HyperCar 元数据](https://api.github.com/repos/fw867/hypercar/releases/tags/v0.1.0.689) 和 [Slipstream 元数据](https://api.github.com/repos/cfraz89/slipstream/releases/tags/slipstream-v0.8.1)，再用 `git ls-remote` 对实际标签。不能只看 target_commitish 为 main 就认定与最新源码一致。后续若使用本地构建，需另记签名类型、实际源码提交、依赖锁和新散列，不沿用发布散列。

## 平台条件

### HyperCar

- [H/app/build.gradle.kts](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/build.gradle.kts) 与 [H/docs/BUILD.md](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/docs/BUILD.md) 指向 Android 12 起（minSdk 31）、targetSdk 34、compileSdk 35、arm64-v8a。若需要重建，使用其固定源码和独立 Android 环境，JDK 17、SDK 35、NDK r27c、Rust stable、aarch64-linux-android、cargo-ndk。该工具链不用于 HAP。按上游许可及合法资源条件构建，不导入其认证材料。
- [H/app/src/main/AndroidManifest.xml](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/AndroidManifest.xml) 申明蓝牙连接、扫描、广播，附近 Wi-Fi 设备、Wi-Fi 和网络状态与切换、组播、联网、通知和前台服务等。[H/README.md](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/README.md) 指出 Android 12 / 12L 还需要定位权限及定位服务。以系统实际提示为准，记录权限是否可用，不公开设备地址。通话、联系人、录音与本轮基础通信无关，无须为对照授予全部可选权限。
- [K/session/StartupRequirements.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/session/StartupRequirements.kt#L54-L74) 和 README 区分画面来源。自绘 UI 需要 Shizuku。小米 CarWith（支持的设备和插件）或手机自带无线 CarLife+ 的基础投屏可不依赖 Shizuku。部分静默入网和蓝牙辅助另依赖系统确认或扩展授权。优先使用已有的普通权限路径，不增加提权工具，不把仅依靠扩展能力得到的结果归入普通权限组。
- [H/docs/VALIDATION.md](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/docs/VALIDATION.md#L8) 记录 MGU 组的自绘及 CarWith 音画反馈、ID8.5 单车复用配对后由车机邀请回连。第 21 行另有同网重复注册问题和普通 LAN 测试。不能据此确认当前 APK、所有固件、首次配对、二次上车、音源切换或本人的车均已验证。Android 记录不能用于鸿蒙 P2、P3。

### Slipstream

- [T/slipstream-android/gradle/slipstream/build.gradle.kts](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/gradle/slipstream/build.gradle.kts#L47-L55) 与 [发布标签对应配置](https://github.com/cfraz89/slipstream/blob/e9be8cb34e7fc0425847183c97dc8492f1bd8e5b/slipstream-android/gradle/slipstream/build.gradle.kts#L44-L57) 均设置 minSdk 33（Android 13）、targetSdk 36、compileSdk 36.1、arm64-v8a。选择 generic 路径核对 [T/slipstream-android/app/generic/AndroidManifest.xml](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/app/generic/AndroidManifest.xml)，蓝牙、附近 Wi-Fi、组播、网络状态、通知及前台服务均需按实际授权核验。系统预装版的特权清单不适用于普通 APK。
- [T/README.md](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/README.md) 说明普通机型方案依赖无线调试和 shell 服务，未见要求 Shizuku。该路径不能等同普通三方权限。[T/slipstream-android/known-to-work.md](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/slipstream-android/known-to-work.md) 仅列 Pixel 8、Pixel 10 和 CFMOTO 1000MT-X，未确认 BMW ID8.5。
- 上游 APK 因 Android Auto 部分按 AGPL v3 发布。另有 [依赖和验证策略缺口](AUTH_FEASIBILITY.md)。因此只记录版本用于比对，不以该方案做实际认证对照，未核清许可和验证策略前不引入其代码或绑定车辆。

### 卓易通

[华为产品支持页](https://consumer.huawei.com/cn/support/content/zh-cn16078442/) 仅说明鸿蒙电脑应用安装场景及第三方产品属性，不能外推为手机容器对 Android BluetoothServerSocket、SDP 服务注册、Network.bindSocket、指定网卡 mDNS 或前台服务的完整支持。本次未找到可验证这些手机接口的公开能力契约，分别记为未知。若未来有正式接口说明，只按公开接口和普通权限测试。本轮不安装容器，也不假设能使用无线调试、特权服务或底层原始套接字。

## 后续停车对照表

仅在可用设备、合法来源和用户授权均具备时执行。相同停车位置、同一车机、相同固件及连接菜单，一次只让一个测试手机参与。首配和已有配对回连分别记录，无需清空原车已有记录。若没有合法可用的 Android 环境，标记未测即可。

1. 记录平台、系统大版本、构建散列、连接来源、普通或扩展权限、是否已有配对。只使用随机试验号，不保存 VIN、车主、设备名、网络名、实际地址或认证内容。
2. 分别测试蓝牙授权、服务可见、车机入站及对端匹配。逐次记录通过、未通过和耗时。没有证据的阶段填未观察，不能由界面图标倒推下层成功。
3. 后续只有获准协议实现才能继续。逐项对照验证结果、Wi-Fi 入网、目标网络绑定、服务发现、车机邀请或端点、控制会话、首帧、音频和回传触控。HarmonyPlay 当前应停在自身已实现边界。
4. 手动断开，检查资源释放，再以相同配置复测。Android 通过而鸿蒙失败时优先比较同一阶段的权限、网络和回调条件。两者失败时复核车机设置与可观测证据，不直接归因于车辆认证失效。
5. 只汇总脱敏分类和统计，不自动上传 Android 原始日志、设备描述或网络抓包。若另需公开提交，先明确内容并获本次授权。
