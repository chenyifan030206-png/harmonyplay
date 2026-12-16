# HarmonyPlay 0.2.8 — 最后一轮可判定实验与执行规范
日期：2026-12-16。状态：PLAN_ONLY；本文是冻结的实施计划，不是软件交付。
任务所有者负责技术路线与验收；Dot 负责云端实施、构建、复核及一次驻车验证交接。不得擅自另开技术路线或无限迭代。

## 0. 冻结输入、任务范围与停止规则
- 基线：PR #8，d43acb4cef35cd198e71063018c4d693027e6872；其 Android 补丁固定 HyperCar v0.1.0.699 / 7cedbc82472d970ce42202c85f46a423f4e27489。原生工程沿用 PR #7（9bb2465fbdc311f568d52f62bdd98e01bf75b63b），核对基线树中原生文件。不修改 main，不覆盖已发布 AppTest 版本。
- 实机证据：用户私有 HyperCar .691 导出 2026-12-16 19:17；两次主要尝试，三次 iAP2 握手；最近一次约 6.08s 收到蓝牙连接，7.866s 获得参数，12.290s 网络绑定，14.813s 本地控制服务注册，20.410s 结束失败。已收到 BMW IDC23 提供的端点（IPv6 link-local），兼容层 LinkProperties 报 IPv4、有 IPv6 组播观察但未给出 IPv6 地址；控制 TCP ENETUNREACH 多次；无远端控制 TCP 或邀请；车屏/音频未知。Shizuku=false。车机证书和签名验证只说明对应阶段，不能证明完整会话授权。旧测试档案为 ID8.5，实际硬件为 IDC23；PR #8 已修正默认档案建议为 ID9。
- 未取得 0.2.7.1 的真实手机失败日志；仓库公开 Issue #1 是合成测试。不得把用户对新 APK 的反馈当作已定位的代码异常。若本地已有脱敏日志，随 P0 归档并报告；没有也可按本计划继续，不向用户要求重复同样的材料。
- 已知 PR #8 269 组/2823 项单测通过但无车屏证据；PR #7 原生 TCP 仅自有台架，原生不包含完整 CarPlay 接入。禁止再把单测数量作为主要进度。
- 只构建一次最终测试交付：原生 AppTest APP + 如有实质修复的 Android APK（两者共同组成同一版本 0.2.8）；使用一个测试清单、一次用户回传。云端允许在交付前修复编译和测试缺陷，不新增用户试验版本。若已有 APK 无需变更则复用 #8 并记录哈希。
- 只使用公开 API、用户明确授权、正式合作/认证的协议入口。保留既有认证和配对确认；不构造、复制或修改身份/凭据以绕开认证，不获取受限设备标识，不尝试提权，不修改系统网络策略或安全控制。无正式可用的原生 CarPlay 接入则不实现车端协议仿冒，不将本地媒体标作 CarPlay。车端测试仅驻车 P 挡，目标为车主本人明确选择的车辆。
- 本次最终判定后停止自动开发；失败时交付定位和可用替代方案，不发第 0.2.9 个试验包。

## 1. 逻辑链与架构（固定）
Android 兼容栈 A：既有上游连接状态机 -> 同一连接的网络租约 -> 网络就绪检查 -> 既有已授权会话 -> 自有驻车内容 -> 媒体管线 -> 用户车端确认。
原生 B：原生网络租约 -> IPv4/IPv6 自有受控对端实测 -> 同一车载 Wi-Fi 的原生只读观察 -> 原生媒体能力实测 -> 如存在受支持的车载 SDK/接口则按其授权接入，否则保留独立本地功能。
不把 B 当作 A 的透明网络代理；两个运行环境的 socket、权限、接口编号和网络句柄不互通。禁止建立通用转发、跨容器特权服务或隐蔽网络通道。各端只交换用户预览确认的脱敏摘要，禁止共享认证材料或原始车机标识。
核心决策：如果 A 与 B 在自有双栈台架上均正常，车内失败仍需区分网络租约、目标服务可用性及正式授权；如果 B 可用而 A 不可用，支持兼容环境差异的假设但不证明容器具体实现；如果 B 也失败，不能再以移植代码可以解决为前提。

## 2. 子代理任务划分、依赖和执行顺序
主代理：建立 feature/harmonyplay-final-0.2.8-execution 从本规划分支派生；先读取全文。每个子代理使用独立工作树/分支，不直接合并 main。输出 commit、实际文件/接口、测试证据、阻塞原因。P0 -> P1/P2/P3 并行 -> P4 集成 -> P5 单轮交付。不得虚构子代理运行；平台不能启动子代理时由主代理顺序执行并报告。
P0（主代理，先于其他任务）：固定上游版本和原生 SDK；复原 #8 补丁并核验 hash/许可证；阅读以下真实文件和最新设备失败记录（若有）；生成 baseline.md（版本、构建环境、实际源码调用链、差异、缺口）；无实机不标实机通过。
P1（子代理 A）：Android 兼容版，负责路由和日志，维护已有真实连接与媒体模块，不重写协议。
P2（子代理 B）：原生鸿蒙网络双栈、权限实测、AppTest；保留已有应用身份。
P3（子代理 C）：原生自有媒体、Android 现有驻车卡片和文件音频的离车实际验证；官方接入可行性判定。仅在有正式可用的接入路径后将媒体接入车端；不自行实现未经支持的认证。
P4（主代理或独立 QA）：代码审核、测试矩阵、安装包验证、日志和 UI 集成。
P5（主代理）：提供最终用户测试清单和结果判决脚本；一次用户回传后按冻结判定表给结论。

## 3. P1 Android 实现规格
源码根基：integrations/hypercar-drive-0.2.7/README.md、BUILD.md 和 hypercar-7cedbc8-linkprobe.patch。按 README 恢复固定上游；检查 HyperCarRepo.kt、WifiJoiner.kt、WifiJoinDiagnostics.kt、BoundControlRoute / ScopedControlRouteTest、HeadUnitProfile.kt、ParkedSessionTest 等实际文件（新增或改名必须在 P0 对账）。原生路径不可由 Android 代码直接调用。
A1 连接控制：保留上游状态机、系统确认、已配对目标选择和原有认证，不改报文、身份、认证、握手时序。IDC23 档案采用现有 ID9 建议，用户确认，不静默改设置。PR #8 已实现的路由等待先复核后复用，不重复写。
A2 设计纯逻辑数据结构（Kotlin，按实际源码命名适配）：
```kotlin
enum class Evidence { PRESENT, ABSENT, UNKNOWN }
data class LeaseKey(val attempt: Long, val generation: Long, val networkHandle: Long, val iface: String)
data class LinkFacts(val key: LeaseKey, val v4: Evidence, val v6LinkLocal: Evidence,
    val v6OnLink: Evidence, val observedAtMs: Long)
enum class RouteGate { READY_CANDIDATE, WAIT_SOURCE, WAIT_ROUTE, UNKNOWN, LOST, EXPIRED }
interface RouteObserver {
    fun snapshot(key: LeaseKey): LinkFacts?
    fun cancel(key: LeaseKey)
}
```
数据必须来自真实 ConnectivityManager.getLinkProperties(network) 和同一接口；必要时用公开 NetworkInterface 查询作独立观察（与框架结果分开，不能用其他接口补齐），使用 onLinkPropertiesChanged，按 Android 官方 Network/LinkProperties/WifiNetworkSpecifier API 实现。只在同一租约有地址、作用域和非默认直连路由时报告 READY_CANDIDATE；它不是 TCP 或会话成功。IPv6 源和路由缺失分开；无信息 UNKNOWN；默认路由和全局 IPv6 不是链路本地路由的替代。
A3 在原有路径记录 NETWORK_REQUEST / AVAILABLE / LINK_PROPERTIES / BIND / ROUTE_GATE / TCP_RESULT / LOSS，原有明确授权的网络及端点约束不放宽。不得因 missing_source 生成地址、修改路由、扫描子网或试探端口。已有 #8 受支持路径保留既有安全检查，未经验证的端点不尝试；同一租约换网即取消并释放 socket。Android callback 过期/并发触发以 generation 过滤，取消幂等。使用 monotonic elapsedRealtime 而不是混用墙钟。
A4 单独实现 BenchDualStackActivity（或复用现有诊断页）：用户手填自有台架电脑地址/端口和一次性随机测试码；只允许当前已确认 Wi-Fi 的直连目标（不得用作任意代理）；IPv4 与 IPv6 单播各发送固定测试消息并校验回执。IPv6 scope 与实际接口一致；仅支持 SDK 允许的接口，不能则明确报 UNSUPPORTED。每次最多一次连接/地址族，3.5 秒超时；不扫描、不自动猜地址。TCP 连接、远端 nonce/摘要匹配分开记录。默认网络为蜂窝不代表局域网不可用；绑定单 socket，不修改系统默认路由。
A5 入口可用性：启动页提供「离车网络测试」「连接已配对车机」「导出报告」；不可用按钮注明原因。检查系统权限被拒、Shizuku=false、未选择目标、离线时不崩溃。PR #8 驻车卡片/单曲继续保留；复核只有实际用户选择且已有受支持会话时才送媒体。原始日志不公开上传。
A6 不再对 Shizuku 启动进行猜测性改造。仅检查官方支持的授权方式；本机不能用 ADB 配对码时标 NO_SUPPORTED_ADB_ROUTE；HDC 不替代 Android Shell，不能借助调试或签名扩大权限。

## 4. P2 原生实现规格（关键新增：真实 IPv6 双栈对照）
源码：diagnostics/harmonyos/entry/src/main/ets/probe/WifiHandoff.ets、LinkFamily（实际后缀从仓库读取）、pages/HandoffPanel.ets、pages/Index.ets、EntryAbility.ets、module.json5、AppScope/app.json5。现有 WifiHandoff.open() 仅在 WIFI_ADDRESS_SEEN 的 IPv4 状态下构造 socket；现有 IPv6 分支是观察而不是端到端连接。修正该测试结构，不破坏旧 IPv4 逻辑。
B1 声明和权限：现有 GET_NETWORK_INFO、INTERNET、ACCESS_BLUETOOTH、MICROPHONE；逐项核对实际 SDK 26.0.1.130（或当前 AppTest 工程实际版本）声明和华为官方文档。网络测试仅需前两项及官方规定的最小权限；蓝牙、麦克风仅在对应操作时申请；地图按需使用位置权限。记录 manifest、授权类型、真实 API 回执及错误码。AppTest 签名不是 system_basic；官方受限权限只有在明确可申请且用户同意时才提交，不擅自申请或伪造。不要引入系统级权限清单。
B2 纯函数模型：LinkSnapshot{runId, generation, netId, interfaceName, addresses[{family,prefixLength,scope}], routes[{family,prefix,interface,hasGateway,excluded}], observedAtMonoMs}；statusV4/statusV6 独立。保留 getAllNets -> getNetCapabilities -> getConnectionProperties；选择单一经用户确认的 Wi-Fi；未知或多网络不自动选择。先按官方支持的方式监听链路变化，若 SDK 无公开回调则有限轮询。IPv6-only 不再因为无 IPv4 地址被判为测试不可用。重用 LinkFamily 的地址/直连路由判断；修复 Link.same() 只比较 IPv4 的限制，租约变更需比较 netId、iface、所选地址族的源及 route generation。
B3 实现 DualStackBench.ets，伪代码（不是已验证的 SDK 函数签名）：
```text
run(family, userApprovedBenchPeer):
  require foreground, user confirmation, single confirmed Wi-Fi
  lease = snapshot()
  check source, scoped on-link destination and interface
  if missing/unknown -> bounded observation; else continue
  tcp = socket.constructTCPSocketInstance()
  bind source/port 0 with correct SDK family enum
  await lease.handle.bindSocket(tcp)
  verify lease and local endpoint again
  connect only the explicit owned test endpoint
  exchange fixed nonce + digest; verify remote response
  finally close; cancel on network changes/onBackground
```
核对 ArkTS SDK 对 IPv6 zone/scoped address 和 socket family 的真实签名。如 ArkTS API 确实不支持 scope，且官方 Native API 有公开的 per-network binding，允许新增小型 N-API 模块：只做上述自有台架连接；使用公开 getifaddrs/if_nametoindex（以 SDK 头文件为准）、sockaddr_in6.sin6_scope_id、公开网络绑定 API、poll/close；不得修改路由、使用系统私有库或绕过沙箱；没有公开网络绑定或 scope 支持则明确 UNSUPPORTED，不退回不受约束的默认网络。Native 与 ArkTS 各自的事实分开报告。禁止把语法示意直接当作可编译接口。
B4 离车台架：提供 Python3 脚本（独立 AF_INET/AF_INET6 listener；IPv6 V6ONLY、仅绑定操作者指定的测试接口；显示测试码和端点；每次校验 nonce/摘要；绑定失败明确返回），不开放互联网服务。使用用户自己的双栈电脑/路由器；台架结果须由真实手机回传，云端回环仅算 HOST。
B5 驻车模式：同一辆车、同一受确认 Wi-Fi、相同时间窗口只读采样 0/2/5/10/20/40/60s（尽量记录实际 monotonic 时间及偏差），UI 前台；若无法在保持同一连接的条件下切换环境，记录 SEQUENTIAL_NOT_SAME_LEASE，不宣称同步对照。原生可见 IPv6 link-local 及直连路由只表示本地候选；无经平台正式授权的车载服务入口时，不主动连接车端协议或广播模拟服务；只读观察独立于 A 的连接。允许官方 mDNS API 对自有台架服务做注册/发现双向验证，手机自收、远端收取、远端 TCP 回执分别标记。车内无远端证据时记 UNKNOWN。
B6 UI：在现有 HandoffPanel 内新增「IPv4 台架」「IPv6 台架」「驻车网络观察」三入口，不新增无关模拟器。结果显示源地址/路由/绑定/对端回执四列，实际地址仅本地显示且可关闭，报告脱敏。生命周期使用现有 EntryAbility 结束逻辑，后台取消，重进需用户开启。原生应用保持已发测真实 bundleName 和签名身份，versionCode 高于后台已发最高值，展示 commit 与包版本，不自动提交正式上架。

## 5. P3 真实媒体能力与支持的车载接口
C1 复核 #8 自有驻车卡片、MediaCodec H.264、文件选择器和本地 PCM 单曲实现。测试实际 Android 安装环境可打开主页面、授予/拒绝可选权限、选择文件、播放/停止、连接失败后可操作；本地可播不是车载音频。无真机则给出清晰测试入口，主机单测只报告主机。
C2 原生本地媒体：优先复用 NativeProbes.ets、AudioCheck.ets、Codec.ets 和已有 UI。公开媒体选择器取得用户选定的未加密音频，AVPlayer 或 SDK 推荐公开 API 播放/暂停/停止；可选自有 Canvas 绘制驻车卡片，使用 SDK 公开编码接口输出短段 H.264，记录 codec 实际输出、解码及帧计数。只有真实地图服务 SDK 已可用且有合法密钥时才接入公开导航预览；否则保持明确的导航未接入状态，不伪造转向、地图或车屏。屏幕采集仅在用户明确同意时采用官方 AVScreenCapture，非必需不申请。不得捕获受保护内容、跨应用触摸注入或读取其他应用私有数据。
C3 官方合作/接口调查（限一次文档核验，不反复研究）：Apple CarPlay、华为 HiCar/车载服务、目标宝马实际支持列表及其 SDK/权限。列出设备角色、平台、是否可供普通开发者、所需合作/授权、SDK 真实可获得性、接口签名。确认接收端 SDK 与手机端能力不是同一回事；只有具备受支持的端到端接口和用户授权才实施真实车端媒体适配。不具备则结论 NATIVE_CARPLAY_PROVIDER_UNAVAILABLE，停止原生协议移植。HiCar 不等于 CarPlay；不改变车机固件。
C4 原生功能与 Android 车端功能必须分栏：NATIVE_LOCAL_PLAYBACK、ANDROID_LOCAL_DRAW、FRAME_ENCODED、FRAME_WRITTEN、RECEIVER_DISPLAY_CONFIRMED、RECEIVER_AUDIO_CONFIRMED、NAV_CUE_CONFIRMED 各自单独记录，不得用前一项自动填后一项。

## 6. 日志规范（两端一致，schema 3）
事件字段：schema=3, build, commit, platform=NATIVE/ANDROID, source=HOST/BENCH_PHONE/CAR_PHONE/RECEIVER_USER, runId, leaseAlias, generation, elapsedMs, stage, result=PASS/FAIL/WAIT/UNKNOWN/UNSUPPORTED/NOT_RUN, code, detailCategory, evidenceKind。单次运行 monotonic time 从 0 开始，wall-clock 仅供两端粗略对应。阶段顺序真实事件，不强制补齐；终止后旧 callback 不更新结果。导出 summary.json + timeline.jsonl（限量、轮转、可离线保存）。
必备错误区分：PERMISSION_DENIED, API_UNSUPPORTED, WIFI_NOT_VISIBLE, MULTIPLE_WIFI, SOURCE_MISSING, ROUTE_MISSING, ROUTE_UNKNOWN, SCOPE_MISMATCH, NETWORK_CHANGED, TCP_ENETUNREACH, TCP_TIMEOUT, TCP_REFUSED, BENCH_ACK_MISMATCH, NO_PEER_DISCOVERY, NO_AUTHORIZED_PROVIDER, NO_INVITE_OBSERVED, MEDIA_NOT_STARTED。
脱敏：地址/网段只记录地址族、前缀长度、是否同网，随机租约代号；不得公开 MAC、完整 IP、SSID、VIN、地理位置、原始协议正文、密钥、文件名、导航通知、令牌。无私有日志提交。用户预览后导出/分享；若继承上传模块，使用授权后端或用户手工提交，禁止把长效 GitHub Token 置于客户端；无网络先保存。提供同一份 JSON 结果判定脚本，输入不需要原始日志。

## 7. QA 门槛与最终测试（不能跳）
离车云端门槛 G0：完整 APK build + 单测 + 对应完整源码/GPL；原生使用官方 SDK assembleHap/assembleApp（云端环境如无法获得，提供已验证 Windows 交接和实际阻塞，禁止伪造签名）。只需实际新增边界回归，旧有全量套件运行一次，禁止追求用例数量。验包 manifest、版本、ABI、签名身份、SHA256、真实安装路径；若无实机声明未安装。
G1 纯逻辑用例：IPv4 only、IPv6 only、link-local without route、route without source、wrong interface、global IPv6 only、default-only route、unknown route、late same-lease ready、network switch、late callback、denied permission、two Wi-Fi、user cancellation。预期 READY 仅正确同租约；终止清理全部资源；不向未确认目标发送。
G2 台架集成：Linux/Python 双栈对端 + Android/鸿蒙可用模拟环境先验证；区分本机回环与远端。同一自有 Wi-Fi 真机上 A/B 分别 IPv4 与 IPv6 各 1 次，四格记录实际 source、route、bind、TCP、ACK；无双栈电脑则跳过并标 UNKNOWN，禁止以云端成功填补。可选用原生/Android 公开 API 做 mDNS 台架远端回执。
G3 驻车一轮：停止旧监听，选用户已配对 BMW、IDC23 对应档案，经正常确认。先原生前台 60s 只读网络观察（有可观察 Wi-Fi 时），再 A 使用最终 APK 进行一次正常会话；如同一 Wi-Fi 可以在正常系统授权下保持，记录切换前后，不能保持则分开观察；不强求两个应用同时前台。若用户愿意且有原版 .699，作为同车同档案单次可选对照（不增加新版本）；若 A 早期失败，仅允许一次同版本手动重试用于偶发连接，不能循环刷车机。车端画面、单曲启停、真实导航提示只在受支持会话成立后测试，驻车 P 挡，不驾驶。用户填写四项结果：实际车屏/声音/导航/是否成功断开，未尝试标 NOT_RUN。最后完整导出一次汇总。可选官方 iPhone 只验证车机功能本身，不与 A/B 互相替代。

## 8. 最终决策表（先匹配可靠证据，不强行归因）
- A 经授权会话且车屏确认：ANDROID_DISPLAY_VERIFIED；再分别验音频/导航；只在三者真实通过时称基本功能完整。
- A 无 Shizuku 仍早期失败且同网同端点条件未获证：ANDROID_TRANSPORT_BLOCKED / 原因细分；不得声称 Shizuku 必定是原因。
- 自有台架 A IPv6 失败而 B IPv6 ACK 成功，且其他条件可比：COMPAT_NETWORK_DIFFERENCE_SUPPORTED；若实际车网 B 也有源/路由，则提高原生网络差异可信度，但不是车机可达/认证证据。
- A/B 台架均通过，车机网络仍无有效 IPv6 或邀请：CAR_NETWORK_OR_SESSION_UNRESOLVED；无法区分车机服务、网络策略和会话授权则保持 UNKNOWN。
- B 有本地 IPv6/媒体，但没有正式授权的车载接口：NATIVE_LOCAL_CAPABLE_CARPLAY_PROVIDER_UNAVAILABLE；停止原生协议移植，建议官方支持的 HiCar/CarPlay 硬件或其他车载路径。
- A/B 均失败或证据缺失：FINAL_BLOCKED / INCONCLUSIVE；结束当前项目测试轮，不再制作下一版。
- 任何画面、音频、导航未独立获得车端确认均不得声称通过。

## 9. 文件交付
docs/final-gate-0.2.8/baseline.md、permission-matrix.md、architecture.md、test-matrix.csv、results.schema.json、verdict.py、BUILD.md、USER_TEST_CN.md、FINAL_REPORT.md；实际 Android 补丁/对应源包与原生改动放原目录/独立版本目录；附 APK、APP 的安全私有交付位置和 sha256，不公开原始用户数据、不公开发布。
主代理在独立 Draft PR 列出完成/阻塞、构建命令实际结果、各代理提交、证据来源及最终测试版本。PR 不自动合并，不自动正式上架，不在代码中设置默认真实车辆、密码或 token。若签名/账号需用户操作，只给一次必要的清晰交接。
用户最终执行不超过一轮：安装/更新、离车双栈测试（具备台架时）、驻车一次会话、回传一次摘要。此后仅分析结果，不自动开始下一版。

## 10. 参考资料与代码入口
- PR #7 https://github.com/chenyifan030206-png/harmonyplay/pull/7
- PR #8 https://github.com/chenyifan030206-png/harmonyplay/pull/8
- 原生 Wi-Fi 证据边界 https://github.com/chenyifan030206-png/harmonyplay/blob/9bb2465fbdc311f568d52f62bdd98e01bf75b63b/diagnostics/harmonyos/WIFI_HANDOFF.md
- PR #8 复现 https://github.com/chenyifan030206-png/harmonyplay/tree/d43acb4cef35cd198e71063018c4d693027e6872/integrations/hypercar-drive-0.2.7
- HyperCar .699 https://github.com/fw867/hypercar/releases/tag/v0.1.0.699
- Android Network https://developer.android.com/reference/android/net/Network ; LinkProperties https://developer.android.com/reference/android/net/LinkProperties ; WifiNetworkSpecifier https://developer.android.com/reference/android/net/wifi/WifiNetworkSpecifier
- Huawei Network Kit https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/js-apis-net-connection/ ; Socket https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/js-apis-socket/
- 权限 https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/app-permission-mgmt-overview/ ; 受限权限 https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/restricted-permissions/
- RFC4007 https://www.rfc-editor.org/rfc/rfc4007 ; Apple CarPlay https://developer.apple.com/carplay/
