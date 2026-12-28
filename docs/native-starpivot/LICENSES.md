# 对应源码和许可

- [HyperCar .699](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489) 按 [GPLv3](../../native/hypercar-core/COPYING) 使用。2026-12-21 的 HarmonyPlay 移植修改包括链路状态机、授权提供方接口和配对验证、二进制 plist、资源状态、控制帧、HID 描述符、H.264、RTP 和时序封包，详见 [源码映射](SOURCE_MAP.md)。对应 Rust、ArkTS、C++、清单、资源和构建脚本位于同一提交的 [native/hypercar-core](../../native/hypercar-core) 和 [apps/harmonyplay-native](../../apps/harmonyplay-native)。本次新增的组合工程按 GPL-3.0 交付，保留各第三方原许可及声明。新工程范围外的历史文件继续遵循各自权利说明。
- [StarPivot](https://github.com/XiotenStellar67/StarPivot/tree/e2400995fa936f162b0f5d321e406d4da8d095c5) 的 HDC 帧处理派生代码保留 [MIT 原文](../../third_party/starpivot/LICENSE)。Copyright (c) 2026 天狼星蚀 (XiotenStellar67)。
- [包内许可目录](../../apps/harmonyplay-native/entry/src/main/resources/rawfile/licenses) 包括 GPLv3、StarPivot MIT、Rust 1.90.0 标准库、OHOS libc++ 和 libc++abi 的 LLVM 许可及 Cargo 构建依赖许可。版本、来源与校验值见 [Cargo.lock](../../native/hypercar-core/Cargo.lock)。OHPM 只引用本地 N-API 声明包。
- 未引入上游 Android APK、StarPivot 工具箱、配对材料、设备私钥、Apple 身份、个人签名或原始日志。开源代码许可不授予车机平台身份、认证或分发资格。

新增配对与验签实现源自同一 GPLv3 基线的 srp6a.rs、pairing.rs、Mfi3AccessoryVerifier.kt、Mfi3CertificateEncoding.kt、Iap2SenderSession.kt 和 WifiIap2Protocol.kt。RustCrypto、CMS、X.509、RSA、P-256 及大整数依赖的许可随包附在 cargo.txt。两组公开附件 CA 取自[固定资源目录](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/resources/io/github/hypercar/iap2)，仅用作签发者校验，来源见上游 Mfi3AccessoryVerifier.kt 注释。它们不提供发送端身份或签名能力。

2026-12-23 的 303 修改继续沿用同一 HyperCar GPLv3 基线，涉及 Iap2LinkEngine.kt、Iap2SenderSession.kt、Iap2EaSessions.kt、Iap2NowPlaying.kt、RouteGuidanceSession.kt 的相关逻辑。原生适配范围见 SOURCE_MAP.md。未添加外部库。

2026-12-23 的 304 继续沿用 HyperCar 同一 GPLv3 基线，调整 Iap2LinkEngine、wifi_iap2、rtsp、airplay、modes、screen_resource、screen_session 和 consumer_hid 相关移植逻辑。未引入新的依赖或许可。对应改动见 [IDC23 核查](IDC23_303_AUDIT_CN.md)。

305 的 RFCOMM 调度与自动注册继续使用同一 HyperCar GPLv3 基线。当前上游仅供比对，未新增产品依赖。主机用例不打入 APP。
