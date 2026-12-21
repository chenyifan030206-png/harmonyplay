# HyperCar .699 认证复核与鸿蒙移植边界

核查基线为 [fw867/hypercar 7cedbc82472d970ce42202c85f46a423f4e27489](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489)。复核覆盖仓库内 Kotlin、Rust、资源、构建和协议资料，按蓝牙、Wi-Fi、控制会话及媒体放行追踪调用和失败分支。本文是源码结论，未运行上游或本应用。

**修正上次判断**。上游有实际的附件验签实现和控制器身份管理代码。未发现源码需要向外部索取一个名叫 AuthorizedProvider 的服务，也没有依据断定鸿蒙无法实现这些算法。这个名称来自 HarmonyPlay 的隔离接口。当前 BLOCKED_AUTH_PROVIDER 指本工程缺少按规范可接入的原生认证实现与授权身份来源，不能由安装包签名、HDC 授权或系统蓝牙配对代替。

## 谁向谁证明什么

1. **蓝牙和链路层**。系统已配对、RFCOMM 接入、Detect 与 SYN/ACK 只建立传输。上游 [Iap2SenderSession.kt 第 401–509 行](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L401-L509) 按控制版本和硬件档案安排认证、问候、凭据与会话启动。IDC23 和 MGU 的顺序并不相同。
2. **附件真实性**。手机请求并验证车机附件证书。AA01 承载证书，按序列号查询的分支可复用已取得的证书，缓存未命中时继续获取证书。每轮重新产生随机挑战 AA02，由附件签名后返回 AA03。拒绝错轮签名、超时、无效证书与 AA04。只有验签完成才确认附件公钥和成功状态，随后才有 AA05、可用性通知、热点配置 5702/5703 或会话 4300/4301 等分支。见 [认证与缓存](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L1490-L1685) 和 [热点与端点组合](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L1365-L1484)。AA05 不能证明已投送。
3. **信任来源**。[Mfi3AccessoryVerifier.kt 第 53–218 行](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Mfi3AccessoryVerifier.kt#L53-L218) 加载 mfi2-accessory-ca.pem 与 mfi3-accessory-ca.pem 两份公开 CA 资源。它核对唯一非 CA 叶证书、IPA_ 主体、签发时间下限、签名用途、EC 256 位或 RSA 至少 1024 位、固定签发者及 PKIX 路径。系统解析失败时仅对限定格式使用 BouncyCastle。离线校验禁用在线吊销查询，旧 RSA 的 PKIX 验证日期取签发日。另见[挑战签名检查](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Mfi3AccessoryVerifier.kt#L266-L298)。公开信任锚可用于验证附件，不能给手机签发身份。
4. **AirPlay 配对身份**。[pairing.rs 第 37–80 行](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/pairing.rs#L37-L80) 在应用自己的文件中读取或生成 Ed25519 密钥对与 UUID。它和附件证书属于不同信任关系。初次 Pair-Setup 通过 SRP 协商，校验服务端证明，再验证 M6 加密信封中的接收端 ID、公钥与签名。已有绑定优先 Pair-Verify，临时 X25519 交换后以已保存的接收端公钥核对 M2 的签名和身份，控制器签 M3，验证 M4 后切换同一 TCP 的加密控制帧。见 [M6 验证](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/pairing.rs#L279-L333) 和 [会话及恢复决策](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/airplay.rs#L286-L505)。不从 Android 拷贝身份文件，不以临时生成的凭据替代获授权绑定。
5. **SAP 按档案触发**。[auth_setup.rs](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/auth_setup.rs#L40-L67) 取得附件证书和本轮公钥交换签名，通过 [Rust JNI 回调](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/lib.rs#L730-L734) 和 [RustCoreBridge.kt](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/core/RustCoreBridge.kt#L44-L45) 调用 verifySap。触发位置见 [分支选择](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/airplay.rs#L518-L529) 与 [ID9 路径](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/airplay.rs#L6098-L6111)。ID9 要求成功的加密 Pair-Verify，此处另行执行 SAP 的是无线盒子分支。不能据此断言每台 BMW 都会应答 SAP。
6. **Wi-Fi iAP2**。两条 RTSP 通道都能承载 iAPSendMessage。上游 [WifiIap2Protocol.kt](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/WifiIap2Protocol.kt#L752-L831) 仍核对证书、挑战和签名。[wifi_iap2.rs](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/wifi_iap2.rs#L414-L426) 特别区分本地写完成与验签。替换旧绑定还要求[独立的会话连续性证据](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/airplay.rs#L1030-L1047)。本工程没有启用旧绑定替换。

## 不能直接复制的部分

- 上游 Java 证书工厂、PKIX 策略、BouncyCastle 解析兼容、JNI 回调、Android 服务和 Network 对象不能直接在 ArkTS/NDK 运行。验签原理可以移植，但必须提供等价的证书解析、信任资源来源与使用许可、密钥保护、配对注册及错误处理。未发现必须由手机持有附件私钥的依据。
- [airplay.rs 第 5722–5743 行](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/airplay.rs#L5722-L5743) 的 SETUP 固定声明 iPhone16,1、iPhone OS、17.5.1 和特定构建号。按[执行规范](EXECUTION_SPEC_CN.md)不能在鸿蒙冒用这些声明。当前请求使用 HarmonyPlay、HarmonyOS 及交接方提供的合法标识和版本，不预设车机会接受。GPL 源码许可无法证明拥有发送端平台授权。
- 本次采用已登记接收端、强制验签与 SAP 的保守子集。缺少初次 Pair-Setup 注册、可信接收端绑定和附件校验的鸿蒙实现。对未提供 SAP 的设备会停止，不能当成已完整适配 ID9/MGU。没有把回调改成恒真或导入任何第三方凭据。

## 本包的实际阻塞点

[BluetoothTransport.ets 第 93–94 行](../../apps/harmonyplay-native/entry/src/main/ets/platform/BluetoothTransport.ets#L93-L94) 在真实链路 ACK 后调用 authStart。[accessory.rs 第 28、72–75 行](../../native/hypercar-core/src/accessory.rs#L28-L75) 的进程内引擎没有注册实现，故返回 BLOCKED_AUTH_PROVIDER。这个接口只能由一同编译的 Rust 实现注册，不能在设置中开启。携带数据的 ACK 和已合并字节保留给引擎，SPP 分段写完成才通知引擎。

只有同一轮、同一配对目标和档案的真实结果才可进入 [runtime.rs](../../native/hypercar-core/src/runtime.rs) 的一次性交接。之后 [rtsp.rs](../../native/hypercar-core/src/rtsp.rs#L726-L733) 调用 [session.rs](../../native/hypercar-core/src/session.rs#L138) 在原连接上核对 M2、M4 和 SAP。Wi-Fi iAP2 收发委托同一授权方，完成媒体授权、资源协商和流端口核对后才启动采集。无实现时既没有可用热点凭据，也不会开车机网络、采集或发送。单独配置 APP 签名无法消除上述阻塞。
