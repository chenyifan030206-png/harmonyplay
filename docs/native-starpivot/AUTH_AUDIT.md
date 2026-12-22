# HyperCar .699 认证复核与鸿蒙移植边界

核查基线为 [fw867/hypercar 7cedbc82472d970ce42202c85f46a423f4e27489](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489)。复核覆盖仓库内 Kotlin、Rust、资源、构建和协议资料，按蓝牙、Wi-Fi、控制会话及媒体放行追踪调用和失败分支。本文是源码结论，未运行上游或本应用。

**修正上次判断**。上游有实际的附件验签实现和控制器身份管理代码。未发现源码需要向外部索取一个名叫 AuthorizedProvider 的服务，也没有依据断定鸿蒙无法实现这些算法。这个名称来自 HarmonyPlay 的隔离接口。本次已通过鸿蒙 HUKS、RustCrypto 和原生蓝牙实现该接口。系统蓝牙配对、应用包签名和车机协议认证分别核对。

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
- 上游采用固定 SRP 配对码。本工程由车主在首次注册时输入获授权的配对码，不尝试默认值。控制器标识从本应用 HUKS 公钥派生。本机蓝牙地址由用户选择系统信息截图后识别并核对，或按系统信息粘贴，格式校验不能证明地址属于本机。上游的合成有线标识没有进入 4300，本应用只声明无线组。

## 鸿蒙调用链

1. [BluetoothTransport.ets](../../apps/harmonyplay-native/entry/src/main/ets/platform/BluetoothTransport.ets#L93) 只接受用户选中的系统配对设备。链路 ACK、合并载荷和剩余字节经 [accessory.rs](../../native/hypercar-core/src/accessory.rs#L121) 直接交给 [engine.rs](../../native/hypercar-core/src/engine.rs#L190)。已删除等待外部注册的入口。工作线程与 ArkTS 通过有界通道交接，SPP 帧写完才推进发送状态。
2. [iap.rs](../../native/hypercar-core/src/iap.rs#L433) 按控制版本进入识别或 AA00。AA06 触发重新取证。证书通过后才生成本轮随机挑战，AA02 写完成后计时。AA03 验签通过才允许 AA05，失败即关闭，不复用其他轮次的证书验证结论。解析 5703、4301 的热点、接收端标识、端口、地址及可选公钥。SSID 和密码仅用于当前候选网络。
3. [certificate.rs](../../native/hypercar-core/src/certificate.rs#L182) 解析 DER 或 CMS，选择唯一非 CA 附件证书。核对 IPA_、签发日期、有效期策略、用途、未知关键扩展和 MFi 3 能力扩展。仅信任冻结版本两份公开签发者集合的直接签名。EC 使用 P-256，RSA 按旧 iAP 策略检查签发日。兼容上游限定的旧能力字段和缺少正数前缀的 ECDSA 签名，仍对原证书正文验签。没有引入 Android 的通用证书路径构建或任意 ASN.1 修复。
4. [identity.cpp](../../apps/harmonyplay-native/entry/src/main/cpp/identity.cpp#L30) 生成或打开 HarmonyPlay.Controller.v1。仅使用 Ed25519 公钥和签名，Rust 在发送前复验本机签名。HUKS 拒绝、格式不符或已绑定密钥丢失时停止。不会从 Android 复制私钥。
5. [session.rs](../../native/hypercar-core/src/session.rs#L144) 对无绑定目标执行 Pair-Setup M1–M6。[srp6a.rs](../../native/hypercar-core/src/srp6a.rs) 和 [M6 验证](../../native/hypercar-core/src/session.rs#L504) 核对服务器证明、加密信封及签名。随后首次和重连均执行 Pair-Verify M1–M4，核对 4301 中声明的公钥、接收端 ID 和 M2 签名。M4 后在原 TCP 切换加密，再核对 SAP 证书及公钥交换签名。绑定冲突时没有自动重注册路径。
6. [rtsp.rs](../../native/hypercar-core/src/rtsp.rs#L740) 通过控制与事件通道收取 iAPSendMessage。若车机未主动发 SYN，在主屏 SETUP 后发 Detect。Wi-Fi iAP2 使用独立的序号、分片、挑战、签名和写完成状态，要求与蓝牙、SAP 为同一附件公钥。等待 RTSP 消息应答、资源和流协商。随后 [engine.rs](../../native/hypercar-core/src/engine.rs#L76) 用 HUKS 签名绑定记录并在应用私有目录原子改名。已绑定目标读取时检查签名、目标、地址、接收端标识和附件公钥。媒体发送还需本轮授权和有效网络租约。

## 适配范围

本次保留上轮强制 SAP，且要求 Wi-Fi iAP2 独立完成证明。未提供 SAP、无线附件认证静默、不同链路用不同附件公钥、要求额外双向认证、无有效 4301 目标或仅支持不兼容热点安全类型时会停止。上游部分 BMW 档案使用不同顺序或认证组合。未启用历史绑定迁移或兼容降级。未验证具体车辆能否提供用户可获得的配对码，也未证明车机会接受 HarmonyOS 的真实身份声明。

## 302 接入后核查

300 的四次 IDC23 记录在 BT_ACCEPTED 后分别经过 5、0、3、1 毫秒出现 SYSTEM_ERROR 0。该事件由旧版 [CarSessionCoordinator](../../apps/harmonyplay-native/entry/src/main/ets/session/CarSessionCoordinator.ets) 兜底生成。未列入白名单的异常进入 SYSTEM_ERROR，缺少安全整数 code 时回填 0。旧版 LINK_BUSY、无数字码的 ArkTS 异常都符合这一条件。旧版发送长度判断会抛出已列入白名单的 IAP2_INVALID_FRAME，单独无法解释这四条记录。缺少首读结果和调用位置，无法从历史导出反推唯一异常。没有将原始用户日志加入仓库。

| 环节 | 源码核对与 302 行为 |
|---|---|
| 接入、首读和回写 | [鸿蒙 Socket 文档](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/js-apis-bluetooth-socket/) 要求同一套接字串行读取，不混用订阅模式。核对配对目标后先发起首读，再关监听和刷新页面。附件阶段限 256 块、128 KiB，读失败、溢出、取消都停止。系统读到零字节仍是 EOF。 |
| Detect、SYN 与 ACK | 对照 [Iap2LinkEngine](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2LinkEngine.kt#L986-L1082)。蓝牙保持被动，忽略可选的保留通道别名，拒绝重复 ID 和无效控制通道。相同 SYN 重发原回复，新 SYN 更换序号。裸 ACK 或携带首个控制数据的 ACK 都要匹配本轮已写回复。附件交互等待期间按协商间隔发送真实裸 ACK，空闲时钟不产生接收数据。 |
| 蓝牙证明、识别 | [Iap2SenderSession](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L397-L491) 在先认证路径仍会请求识别。302 修正 IDC23 跳过该请求的问题。提前更新不能替代新请求的回复。识别体非空，消息清单如存在必须唯一且按双字节编码。证书、挑战及 AA05 不省略。 |
| 端点与网络 | 对照 [Iap2Messages](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2Messages.kt#L422-L513) 与 CarWifiJoinPolicy。支持无 BSSID 的旧式凭据组。允许同一端点重复，拒绝冲突。向鸿蒙候选网络传递 PSK 或 SAE，仍要求本轮真实凭据及接收端标识。 |
| 建立加密控制 | 核对 session.rs、srp6a.rs、identity.cpp、certificate.rs 与 rtsp.rs。保留首次 M6 和每次 M2、M4、SAP 证明。已绑定车机仍需核验签名和绑定范围。 |
| 无线附件与持久化 | 对照 [WifiIap2Protocol](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/WifiIap2Protocol.kt#L90-L99)。无线声明窗口 32，处理重复或替换 SYN。仅 IDC23 无线通道接受同会话表、正确序号且已写回复的最终 SYN 偕 ACK。该分支只完成链路协商。蓝牙、SAP、无线证明仍需同一附件密钥。写入绑定前检查无线出站队列与待应答命令。 |

仍有兼容边界。未移植 HyperCar 全部链路重传、认证中完整重启、旧式仅 5703 的发现回退及多组无线参数组合。认证交接结束后不继续运行上游长期蓝牙业务循环。遇到不支持的组合会停止。仅进行了编译、链接和包内核对。
