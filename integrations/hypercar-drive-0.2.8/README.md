# LinkProbe Drive · Android 0.2.8.0 (20800)

本目录对应最终 0.2.8 同一轮的 Android 组件。上游校验要求四段版本号。仅供本人在卓易通手动安装调试，未发布商店。既有 APK 没有本轮台架、授权证据和摘要导出，故不能直接复用。驻车测试采用[统一指南](../../docs/final-gate-0.2.8/USER_TEST_CN.md)，不追加测试轮次。

## 来源和复原

- HyperCar 0.1.0.699 [7cedbc82472d970ce42202c85f46a423f4e27489](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489)，沿用 GPL-3.0，完整源码 ZIP 保留原版权、LICENSE、Cargo.lock 和构建文件；二进制与对应源码一并私下交付。修改日期 2026-12-16。
- 先应用 [#8](../hypercar-drive-0.2.7/hypercar-7cedbc8-linkprobe.patch)，SHA-256 `7b67818e5a3ed37eebc3642cca34c3ab6d4477ae7406993a5b46ddd80ff02fc3`，得到树 `803c1ff3b979a1a615c405f1d44cf3233667a21f`。
- 后应用本目录 [drive-028.patch](drive-028.patch)，SHA-256 `f28064aeffe0d0e9f182b401c58d44abd9d05e3c3fa41a2c903bce3504ac1057`，得到树 `4518df1bff251c25685cb07ba6592cc62effb226`。补丁提交 `9bacd00b349ff8572b8038cb728bd14de89fcfa0`，此值由 Gradle 写入 BuildConfig 和报告。它不是 APK 哈希。

在 HarmonyPlay 本次执行分支根目录开始，从空目录复现（JDK 17、Gradle 8.10.2、Android SDK 35、Build Tools 34/35、NDK r27c、Rust 1.100.1、cargo-ndk 4.1.2、CMake 3.31.6、Ninja；Cargo/Gradle 离线命令需提前具备锁定依赖）：

```bash
HP=$PWD
A="$HP/integrations/hypercar-drive-0.2.8"
git clone https://github.com/fw867/hypercar.git ../hypercar-028
cd ../hypercar-028
git checkout --detach 7cedbc82472d970ce42202c85f46a423f4e27489
git apply --index "$HP/integrations/hypercar-drive-0.2.7/hypercar-7cedbc8-linkprobe.patch"
git apply --index "$A/drive-028.patch"
test "$(git write-tree)" = 4518df1bff251c25685cb07ba6592cc62effb226
git archive --format zip -o ../LinkProbe-Drive-0.2.8-source.zip "$(git write-tree)"
(cd rust-core && CARGO_NET_OFFLINE=true cargo ndk -t arm64-v8a -o ../app/src/main/jniLibs build --release --locked)
gradle --offline --no-daemon --max-workers=3 -Dorg.gradle.jvmargs="-Xmx3300m -XX:ActiveProcessorCount=4 -Dfile.encoding=UTF-8" -Pkotlin.compiler.execution.strategy=in-process -Plinkprobe.commit=9bacd00b349ff8572b8038cb728bd14de89fcfa0 :app:assembleDebug :app:testDebugUnitTest --continue
python3 "$A/host_ack.py" "$HP/docs/final-gate-0.2.8/bench_peer.py"
python3 "$A/verify_android.py" app/build/outputs/apk/debug/app-debug.apk ../LinkProbe-Drive-0.2.8-source.zip
```

校验脚本要求该交付实际使用的 Debug 证书，与个人自行重编生成的不同。仅内部验收检查证书连续性；不要传送签名材料。Git 树哈希固定，重新打包的 ZIP 时间戳和他人的调试签名不保证相同。工具运行前请设置 GRADLE_USER_HOME，将 SDK 的 build-tools/35.0.0 加入 PATH。host_ack.py 编译仅在 HOST 运行的 Java 调用器，使用本应用已编译的 Kotlin Proof 和主代理 Python 端的 serve，只在 127.0.0.1 和 ::1 各交换一次；不绕过手机端的地址检查。

## 实现边界

1. [WifiNetworkSpecifier](https://developer.android.com/reference/android/net/wifi/WifiNetworkSpecifier) 仍由原 WifiJoiner 提交，系统确认、上游档案、[LinkProperties](https://developer.android.com/reference/android/net/LinkProperties) 及 #8 BoundControlRoute 的等候和端点验证不改。AndroidRoute 分开记录框架可见的 IPv4、同接口 IPv6 链路本地源与直连前缀。ROUTE_GATE 才对应现有控制端点；READY_CANDIDATE 不等于 TCP 成功。onLinkPropertiesChanged 使用回调提供的属性，旧请求、接口切换和终止后的回调不能借用新租约。SessionSocketLease 失效立即关闭尚未移交的 Java socket。没有新增车端探测、地址生成、代理、路由修改。
2. 离车入口只在单个非 VPN Wi-Fi 上，用户确认后用 [Network.bindSocket](https://developer.android.com/reference/android/net/Network#bindSocket(java.net.Socket)) 绑定单条连接与本地源。仅接收手填私网/链路本地 IPv4 或链路本地/ULA IPv6，端口 1024–65535，不解析域名。IPv6 链路本地地址由手机真实网卡索引定域；API 31/32 的公开路由类型不完整，本实验入口返回 UNSUPPORTED。每次点击仅一个地址族、一个连接、3.5 秒总时限；退至后台或换网即停。只有 16 字节新随机 nonce 和 SHA-256 回执都相符才输出 REMOTE_ACK。八位码仅供可信局域网临时台架验证，摘要不是通用身份认证，不能复用其他密码。
3. Rust 仅在原有密钥及接收端校验、RECORD 接受后发本地无参事件。Kotlin 必须再核对当前引擎、用户选择的已配对接收端、有效租约、投送所有者与 connected 状态才记录 AUTHORIZED_SESSION 并进入驻车卡片。握手、凭据、系统授权、证书和配对代码不变。FRAME_WRITTEN、AUDIO_SIGNAL_PACKET、NAV_CUE 都不能用于证明接收端结果。离车页另有本机选曲试听，不涉及其他应用音频。
4. 仅驻车确认框的手工勾选可记录本人测试环境不提供受支持的 ADB 配对入口；Shizuku 未就绪本身不等于没有 ADB。ADB 非必需，不获取受限权限。实验未新增权限。原有高级功能与旧版本机原始日志仍在，不用它们提交本次诊断。只用首页“导出报告”：预览后由用户选保存位置，ZIP 仅含 summary.json 和 timeline.jsonl；事件采用枚举、随机别名和单调时间。提示未勾选手机的台架只记 HOST，手填接收端结果单独标 RECEIVER_USER。内存最多留 8 个运行、每运行最近 112 个事件，进程退出前保存。
5. 交付验收只含 HOST 软件编译、宿主回归、双回环报文与验包，未连接真实手机/卓易通/BMW；真机 IPv4/IPv6、外部回执、系统配对、安装、车屏、声音和导航均未实测。不得把本实验判为原生鸿蒙 AppTest 成功。
