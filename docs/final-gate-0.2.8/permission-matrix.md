# 0.2.8 / P2 原生权限、双栈证据和 AppTest 闸门

范围为 `diagnostics/harmonyos`，应用身份和原双层图标不变。权限来源为
[华为系统授权清单](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/permissions-for-all/)、
[用户授权清单](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/permissions-for-all-user/)、
[受限权限](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/restricted-permissions/)；
对照已取得的华为 DevEco CLI 文档和 `entry/src/main/module.json5`。本轮没有受限权限申请。
**未取得华为 26.0.1.130 发行 SDK 的本机声明或实机回执**，下表描述应记录的事件和门槛，不宣称系统已经授予。

|权限（ohos.permission. 前缀）|级别 / 授予|触发与公开调用|证据和停止条件|
|---|---|---|---|
|GET_NETWORK_INFO|normal / system_grant|用户确认后注册 Wi-Fi 监听；getAllNets → getNetCapabilities → getConnectionProperties，另读默认网，仅用于辨别|仅一个明确 Wi-Fi；无网 WIFI_NOT_VISIBLE、多网 MULTIPLE_WIFI、缺失属性 ROUTE_UNKNOWN。201 拒绝，801 不支持；无确认不连接。|
|INTERNET|normal / system_grant|自有台架 IPv4：TCPSocket.bind、NetHandle.bindSocket；IPv6：公开 NDK bind 和 OH_NetConn_BindSocket|按族分别记录 BENCH_SOURCE、ROUTE、BIND、TCP、ACK。未通过绑定/校验不发送。EACCES/EPERM 为 PERMISSION_DENIED；TCP_ENETUNREACH、TCP_TIMEOUT、TCP_REFUSED 分开；201/401/801 等已识别的 ArkTS 错误码通过 API_ 前缀保留。|
|ACCESS_BLUETOOTH|normal / user_grant，EntryAbility inuse|保留原有明确点击后的状态检查，requestPermissionsFromUser → getState/getBluetoothScanMode|拒绝不接触蓝牙，不阻断网络。BT_RADIO 仅表示读取回复，不等于建立车载连接。|
|MICROPHONE|normal / user_grant，EntryAbility inuse|仅原有麦克风按钮申请；通过后短时本地采样，无持久化|AUDIO_CAPTURE；拒绝记 PERMISSION_DENIED，不影响本机音频文件选择/播放。|
|文件/媒体/位置|无新增权限|DocumentViewPicker.save 仅保存用户预览过的摘要或时间线；C 的 AudioViewPicker 仅用户所选文件|不申请广泛读写、本地位置或屏幕录制；无地图密钥时导航未接入。|

## 入口及边界

- `pages/HandoffPanel.ets` 默认 HOST。真机本人先选「真机」，分别选择 IPv4 或 IPv6、输入电脑地址、端口 1024–65535 和本轮 8 位台架码，确认同网、自有设备。不要输入电脑的 %zone。停止、后台或销毁取消；前台不自动重启。
- `WifiHandoff.ets` 复用原网络快照；原 206 传输与页面仅移至 `tests/legacy206/` 做主机回归，不参与打包。现网入口仅 `DualStackBench.ets`；原 `Handoff.ts` 的 IPv4 私网、同网段、网关/自身/广播排除和定长分片回执读取仍使用。仅在自有可信网络上使用一次性测试码；摘要加随机挑战不是安全信道或车端凭据，不用于传输敏感内容。
- [Network Kit](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/js-apis-net-connection/) 监听 netLost、netAvailable、netConnectionPropertiesChange。等待地址时仅接受同一网和接口；可用后固定地址族源、前缀、路由和网关快照，绑定后、发送前和回执时重核，发生变化立即停止。台架总时限 3500 ms；默认蜂窝不代替此 Wi-Fi。LinkSnapshot 的原始地址和接口只存在本机内存，不进报告。
- [ArkTS Socket](https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-socket/) 的 NetAddress.family 为 IPv4=1、IPv6=2；没有可证实的独立 scope 字段。不猜测字符串 %zone 支持。针对 IPv6 单独用 [NDK net_connection.h](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/capi-net-connection-h/)，`int32_t OH_NetConn_BindSocket(int32_t socketFd, NetConn_NetHandle *netHandle)`，API 12、libnet_connection.so。`v6_bench.cpp` 只接受链路本地或 ULA 端点；ArkTS 确认同一接口、非默认直连前缀及正确作用域；C++ 用 getifaddrs 校验本机源、if_nametoindex 取本机索引、链路本地 sin6_scope_id；绑源与按网绑定后检查 getsockname/getpeername。只在主事件循环执行非阻塞套接字、零等候 poll，分步返回 BOUND、CONNECTED、ACK。无通用代理或默认网络重试。
- [华为 musl 限制说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/guidance-on-ndk-libc-interfaces-affected-by-permissions/) 对 if_nametoindex 特别提示权限限制；若无索引、拒绝或无法确认本机地址，分别报 SCOPE_UNSUPPORTED、PERMISSION_DENIED 或 SOURCE_UNVERIFIED，绝不降为无 scope 拨号。BIND/TCP 的 NATIVE_API 与源/路由 ARKTS_API、校验通过的 REMOTE_ACK 分列。原生媒体不是车机确认。
- 驻车入口仅前台 0、2、5、10、20、40、60 秒只读记录，计划时间在 detailCategory、实测单调时间在 elapsedMs。CAR_SOURCE_V6 和 CAR_ROUTE_V6 仅指链路本地候选；不向车机连接、广播或投屏。分时环境记 SEQUENTIAL_NOT_SAME_LEASE；未观察远端记 UNKNOWN。最多保留 224 个脱敏事件，确认后由用户选址保存 summary.json 和 timeline.jsonl；进程结束前保存。

## P2 主机核验与实际阻塞

1. 在 `diagnostics/harmonyos` 运行 `node --experimental-transform-types --test tests/*.mjs`（P2 工作树 48 项通过，含 5 项新增主机边界回归），`python3 -B -m unittest discover -s tests -p 'test_*.py'`（11 项通过）。新测试替换系统网络、N-API 和时钟，核对 SHA256 原文格式、分片回执、IPv6-only、ULA/链路本地、错误作用域、无路由、换网、超时、撤销、前后台、只读采样，**不代表真实 IPv6 连接**。
2. 以公开 [JS 声明 8a86234](https://github.com/openharmony/interface_sdk-js/tree/8a86234f0d542e5062e24e948652f5a484d90904/api) 对探针和 C 的 LocalMedia 做 TypeScript strict、skipLibCheck 交叉检查；以 [C 头 584e2d9](https://github.com/openharmony/interface_sdk_c/tree/584e2d9bfe1246abf182395ab69e4dd297f75c20) 的 N-API 和 netmanager 声明加主机 libc 执行 g++ -std=c++17 -Wall -Werror -fsyntax-only，通过。该检查未执行 ArkUI 编译、华为 NDK 链接或真机运行；OpenHarmony 不是 AppTest 的 SDK 替代。
3. 云端 x86_64 选择 JDK17 后运行 `bash tools/cloud-build.sh build`，退出 3，首个缺失依赖为 `Build prerequisite missing: ohpm`。hvigorw、hdc、emulator、可用 KVM 也未检出。官方 [中文发行说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/deveco-studio-new-features-2601/) 标明 .450，[英文](https://developer.huawei.com/consumer/en/doc/harmonyos-releases/deveco-studio-new-features-2601) 为 .449；均配套 Hvigor 6.26.22、ohpm 26.0.1.220，工程 target 26.0.1、compatible 6.1.1(24)。[下载中心](https://developer.huawei.com/consumer/cn/download/command-line-tools-for-hmos) 的 HTML 不是工具包，云端没有取得并验证官方发行归档。不能在此声明 assembleHap/assembleApp、签名、安装或 AppTest 已通过。

## 一次性 Windows 交接（P4 代码集成后；不自动执行）

仅对集成了 C 的干净提交执行，先核 AppGallery Connect 原应用 `com.chenyifan.harmonyplay.nativeprobe` 的最高版本号、原有签名身份和审核权限。候选 0.2.8 / 208 **只有后台最高版本号小于 208 才有效**，否则暂停。用 Windows DevEco Studio 26.0.1.450 Release 的 SDK、NDK、CMake 和自带环境；核实实际 SDK 明细及 arm64-v8a。本次未调用本地 Codex。独立检出后在 DevEco 终端进入 `diagnostics/harmonyos`：

```powershell
node tools/stamp-native.mjs
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
Get-ChildItem -Recurse -File -Include *.hap,*.app | Get-FileHash -Algorithm SHA256
```

首步写入实际输入提交，未盖章显示 UNKNOWN，不应对外发测。确认包内编译后的 bundle、版本、兼容范围、libhpbench.so ABI，验证签名链及原证书一致性、哈希和测试包类型。未签名 APP 不能当作可装包。签名只在授权环境内完成，不入库；按原 AppTest「仅测试」流程核实隐私说明、云检测和本人测试范围。不得上传正式市场；缺发行工具、签名、后台核验或账号时停止。不要求用户在交接前另测其他版本。

## Android 补充对照

增量 Manifest 只增加 `android:exported="false"` 的 FinalGateActivity，不新增权限声明。台架沿用既有 Android 网络/互联网权限；网络读回来自 ConnectivityManager，单 socket 通过 Android Network.bindSocket 绑定；不写系统路由。车机沿用现有附近设备、配对及 Wi‑Fi 确认。导航通知读取为可选、用户显式开通的通知使用权；拒绝时不妨碍台架和已有会话。文件通过 SAF 自选；没有添加广泛存储、定位、麦克风或车控权限。旧上游本机原始日志导出和手动 mailto 并非本轮报告路径；本轮只使用新建的脱敏 ZIP。卓易通实际授权回执未测。
