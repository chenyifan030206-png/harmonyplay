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
- 305 与 HyperCar 使用相同的 Pair-Setup SRP 参数，用户无需输入。控制器标识从本应用 HUKS 公钥派生。本机蓝牙地址由用户选择系统信息截图后识别并核对，或按系统信息粘贴，格式校验不能证明地址属于本机。上游的合成有线标识没有进入 4300，本应用只声明无线组。

## 鸿蒙调用链

1. [BluetoothTransport.ets](../../apps/harmonyplay-native/entry/src/main/ets/platform/BluetoothTransport.ets#L93) 只接受用户选中的系统配对设备。链路 ACK、合并载荷和剩余字节经 [accessory.rs](../../native/hypercar-core/src/accessory.rs#L121) 直接交给 [engine.rs](../../native/hypercar-core/src/engine.rs#L190)。已删除等待外部注册的入口。工作线程与 ArkTS 通过有界通道交接，SPP 帧写完才推进发送状态。
2. [iap.rs](../../native/hypercar-core/src/iap.rs#L433) 按控制版本进入识别或 AA00。AA06 触发重新取证。证书通过后才生成本轮随机挑战，AA02 写完成后计时。AA03 验签通过才允许 AA05，失败即关闭，不复用其他轮次的证书验证结论。解析 5703、4301 的热点、接收端标识、端口、地址及可选公钥。SSID 和密码仅用于当前候选网络。
3. [certificate.rs](../../native/hypercar-core/src/certificate.rs#L182) 解析 DER 或 CMS，选择唯一非 CA 附件证书。核对 IPA_、签发日期、有效期策略、用途、未知关键扩展和 MFi 3 能力扩展。仅信任冻结版本两份公开签发者集合的直接签名。EC 使用 P-256，RSA 按旧 iAP 策略检查签发日。兼容上游限定的旧能力字段和缺少正数前缀的 ECDSA 签名，仍对原证书正文验签。没有引入 Android 的通用证书路径构建或任意 ASN.1 修复。
4. [identity.cpp](../../apps/harmonyplay-native/entry/src/main/cpp/identity.cpp#L30) 生成或打开 HarmonyPlay.Controller.v1。仅使用 Ed25519 公钥和签名，Rust 在发送前复验本机签名。HUKS 拒绝、格式不符或已绑定密钥丢失时停止。不会从 Android 复制私钥。
5. [session.rs](../../native/hypercar-core/src/session.rs#L144) 对无绑定目标执行 Pair-Setup M1–M6。[srp6a.rs](../../native/hypercar-core/src/srp6a.rs) 和 [M6 验证](../../native/hypercar-core/src/session.rs#L504) 核对服务器证明、加密信封及签名。随后首次和重连均执行 Pair-Verify M1–M4，核对 4301 中声明的公钥、接收端 ID 和 M2 签名。M4 后在原 TCP 切换加密，再核对 SAP 证书及公钥交换签名。绑定冲突时没有自动重注册路径。
6. [rtsp.rs](../../native/hypercar-core/src/rtsp.rs#L740) 通过控制与事件通道收取 iAPSendMessage。若车机未主动发 SYN，在主屏 SETUP 后发 Detect。Wi-Fi iAP2 使用独立的序号、分片、挑战、签名和写完成状态，要求与蓝牙、SAP 为同一附件公钥。等待 RTSP 消息应答、资源和流协商。随后 [engine.rs](../../native/hypercar-core/src/engine.rs#L76) 用 HUKS 签名绑定记录并在应用私有目录原子改名。已绑定目标读取时检查签名、目标、地址、接收端标识和附件公钥。媒体发送还需本轮授权和有效网络租约。

## 适配范围

本次保留上轮强制 SAP，且要求 Wi-Fi iAP2 独立完成证明。未提供 SAP、无线附件认证静默、不同链路用不同附件公钥、要求额外双向认证、无有效 4301 目标或仅支持不兼容热点安全类型时会停止。上游部分 BMW 档案使用不同顺序或认证组合。未启用历史绑定迁移或兼容降级。未证明车机会接受 HarmonyOS 的真实身份声明。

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

以上为 302 的核查结果。303 对下列环节做了进一步修改。

## 303 链路恢复和持续会话

对照 HyperCar 固定提交的 [Iap2LinkEngine](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2LinkEngine.kt#L592-L651)、[接收窗口和选择确认](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2LinkEngine.kt#L1056-L1105) 和 [Iap2SenderSession](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L920-L1068)。适用范围为本工程 BMW IDC23 与 MGU 的前台连接。

- [首轮链路](../../native/hypercar-core/src/lib.rs) 和[附件协议](../../native/hypercar-core/src/iap.rs)在实际写回后计时，按对端声明的重试次数及间隔重发 SYN 应答和数据。间隔为零且允许重传时使用 4000 毫秒。重传保留原帧及序号，不再次执行挑战或认证状态迁移。窗口按累计确认推进，扩展确认标出已收数据和待补缺口。乱序缓冲上限 256 KiB，禁止超前确认。重传耗尽会停止。禁重传时不重发数据。
- 认证过程中收到新 SYN 或 Detect 时保留同次读取中尚未消费的字节，丢弃旧队列、认证密钥、挑战、身份声明、热点和分片，重新协商并验签。相同 SYN 有独立去重规则。无线认证还处理合法 RST。按 HyperCar 的 RFCOMM 规则，蓝牙 RST 终止链路。每条协议实例最多重启四次，不延长原认证时限。蓝牙完成交接后、无线提交绑定后若再要求重启，终止现有租约，需重新连接。
- [附件工作线程](../../native/hypercar-core/src/engine.rs)发出交接后继续服务同一条 SPP。等待车机开放窗口时按能力清单重探，前 12 次每 5 秒，随后每 30 秒。认证及等待交接总计上限 120 秒。新识别信息改变能力时重新计算。交接后继续收发、保活、处理订阅和晚到的端点。退后台、取消、蓝牙故障或网络失效时退出。不会开启隐形保活或自动重拨。
- [长期业务](../../native/hypercar-core/src/bt_business.rs)只为 MGU 明确声明的 com.bmw.carplay 协议和 EA 打开能力发起会话，匹配本轮会话编号，等待窗口内最多补开六次。IDC23 不主动开 EA。车机请求播放状态后，仅在无线认证完成时向其报告本应用的停止、播放或暂停状态。HUD 没有可用的本应用导航数据时只报告未激活。未接入第三方播放器、通讯录、外部导航路线、其他 EA 私有业务或 Android 服务。
- 只有经附件证明的 5703 时，预留 3 秒等待 4301。其后允许使用真实热点申请 WLAN 并走[旧式发现](../../native/hypercar-core/src/mdns.rs)。DNS-SD 限当前租约、同接口、源端口 5353、跳数 255，最多 8 个来源，每个来源最多 128 条记录。PTR、SRV、TXT 和同族地址必须来自同一来源，服务地址须等于来源地址。无邀请时要求候选连续稳定 800 毫秒，多目标冲突中止。同步核对邀请及可能晚到的 4301，禁止更换已确定的公钥、接收端、端口或地址。没有猜测网关、默认端口或外网兜底。
- 发现只定位候选。首次配对前用真实接收端标识完成绑定范围检查，保留 Pair-Setup、Pair-Verify、SAP、无线证明及同一附件密钥要求。仍不支持开放、WEP、额外双向身份要求、无法确定唯一目标或互相冲突的多组无线参数。出现热点凭据变化时结束本轮，避免让已批准租约切到另一组凭据。

### 从 300 导出反推所缺证据

| 300 的盲区 | 303 的观察位置 |
|---|---|
| BT_ACCEPTED 之后无法区分页面异常、原生链路占用和系统首读失败 | SPP_PEER_MATCHED、SPP_FIRST_READ_CALL、SPP_FIRST_READ_DONE 或 ERROR、BT_RENDER_CALL 与 DONE、IAP2_BEGIN_CALL 与 LINK_STARTED。首读提前提交，事件可能交错 |
| 不能区分有没有收到字节、哪层拒绝 | SPP_FIRST_RX 的字节数、IAP2_FIRST_INGEST_CALL、IAP2_PREFIX、HEADER、PAYLOAD、BAD_SYN、EARLY_ACK、BAD_ACK 和 WRITTEN |
| SYSTEM_ERROR 0 混合应用错误和无数字码异常 | CONNECT_FAILED 或 BT_MAINTAIN_FAILED、AT_ 操作标记、EXPLICIT_ZERO_CODE 或 NO_NUMERIC_CODE、异常类型和固定错误名。LINK_BUSY 单列 |
| 不知道本轮验签到哪一步 | CONTROL_V1 或 CONTROL_IDENT_FIRST、识别请求和接收、HUKS_OPEN 与 READY、CERT_REQUEST_TX、CERT_VERIFIED、CHALLENGE_TX、CHALLENGE_VERIFIED、PROOF_ACCEPT_TX。无线链路使用 WIFI_ 前缀 |
| 不能确定有没有切到旧式发现及交接后 SPP 是否存活 | WIFI_5703_RX、SESSION_4301_RX、LEGACY_DISCOVERY、LEGACY_DNS_RESOLVED、BT_MAINTAIN、重传和重启事件。清理时汇总收包块数、发送帧数、重传次数、队列峰值字节数、最近的认证事件编号与发送长度 |

事件编号见 [linkEvent](../../apps/harmonyplay-native/entry/src/main/ets/platform/BluetoothTransport.ets)。上游原始消息转储不移植。没有把历史日志的零值解释为某个确定系统错误，也没有把静态核查视为车端运行结果。

## 305 首读与自动注册

304 新导出共保留 6 次失败的尾部，第一次开头被日志窗口截断。6 次均出现 SPP_FIRST_READ_ERROR、SPP_READ_FAILED 2901054，SPP_RX_BLOCKS 和 SPP_TX_FRAMES 均为 0。第 2 至第 6 次的 BT_ACCEPTED 到 SPP_READ_FAILED 分别为 2、4、3、5、6 ms。末尾 LOCAL_WIFI_FLAGS 5 属于 startup 的本机检查，没有车机 Wi-Fi 租约。原始日志未入仓。

[华为蓝牙 FAQ](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/basic-services-kit-faq-0007/) 将 2901054 列为断链时的读错误，SDK @ohos.bluetooth.socket.d.ts 第 212–222 行定义为 I/O error。日志能确定首读失败，不能区分对端关链、本机栈错误或关闭监听引起的时序影响。304 在首读未决时关闭监听，一次报错即结束。305 在会话清理时才关闭监听，先关客户端再关服务端。只在首包前遇到该码或 EOF 时重新接入，最多三次首读失败，总等待 60 秒，单次首读 15 秒。收到数据后再检查已配对设备和目标 ID，然后才启动 iAP2。后续认证错误不触发此重试。

对照 [HyperCar 两个服务 UUID 和入站宽限](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/iap2/Iap2Bluetooth.kt#L100-L129) 及 [IDC23 档案](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/headunit/HeadUnitProfile.kt#L282-L302)，先监听 cafe。IDC23 等待八秒无接入或首读断链后等待一秒，可向同一已选已配对设备的 caff 发起一次安全连接。入站和出站只能有一个读者，迟到的另一连接释放。MGU 保持被动。未操作系统其他蓝牙配置。

核对 [冻结版 srp6a.rs](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/srp6a.rs#L26-L27) 和[本次查询的上游](https://github.com/fw867/hypercar/blob/2a16d26e24888cd5871c711bdb02b719d0c2db88/rust-core/src/srp6a.rs)。Pair-Setup 使用相同的公开固定协议参数，不向用户索取蓝牙确认数字。删除 ArkUI、协调器、N-API 和 Rust 的用户码传递。仅无有效历史绑定且没有绑定冲突时注册，错误的服务端证明、M6 签名、接收端公钥、Pair-Verify、SAP、附件证明均不能授予投送。没有替代身份、未认证路径或多口令尝试。
