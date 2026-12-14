# HarmonyPlay 0.2.0 · Android 环境诊断

**用途：在卓易通内检查 Android 应用可调用的接口。** 安装包名
`com.chenyifan.harmonyplay.probe`，不覆盖 HyperCar、Shizuku 或原有 PhoneLab。
无需连接车辆，不需要先配对 Shizuku。它不启动 Shizuku Server，不模拟车机，不发送画面。
不会向 GitHub 或其他远端发送数据；导出只供本人核对和复制，不包含原始日志。

## 在手机上使用

1. 仅在停车状态下，从可信交付处核验 APK，交给卓易通安装。名称应为“HarmonyPlay 环境诊断”。若容器拒绝安装，记录安装提示，不要关闭系统安全机制。
2. 轻点屏幕顶部彩条，观察本机帧号、绘制频率和坐标。点“检测环境、回环和 H.264”，等按钮恢复。帧率是本机 View 重绘频率，不是编码、显示刷新或传输速率。
3. 点“读取蓝牙状态”时可允许附近设备。程序只查询当前状态，不搜索设备、不配对、不广播、不注册服务。即使出现“仅接口存在”也**没有**建立 RFCOMM 链路。
4. 可选：先调低媒体音量，点测试音。点麦克风，允许后再点一次开始采样；短时采样不保存、不回放。回桌面再返回，查看前后台结果。若容器重建 Activity，结果会重置；这不等于后台服务被停。
5. 点“预览诊断结果”，核对后才点“确认复制”。建议反馈这份 JSON 以及是否在卓易通内运行，不要发送配对码、设备截图、原始日志、车架号或账号。若不想分享，点返回即可。

**如何理解 Shizuku 状态。** 管理器可见不代表服务可用。Binder 不可达是本应用在检测瞬间未能触达，
可能是尚未启动、未投递、隔离或服务结束。若出现“可达 / 未授权”，说明服务可达但未向本诊断应用授权；
不用为诊断应用授权，也不能据此判断 HyperCar 是否被授权。开发设置入口可见只说明 Intent 能解析；
从 Android 跳回鸿蒙设置时不必继续反复配对。应用不查询或猜测无线配对码，不探测调试端口。
[Android 文档](https://developer.android.com/reference/android/provider/Settings.Global#ADB_ENABLED)
说明 USB ADB 开关值会对第三方应用屏蔽，不能用来推断无线 ADB 或鸿蒙 HDC。
[Shizuku 官方指引](https://shizuku.rikka.app/guide/setup/)仅用于具备其受支持调试环境的系统。

## 报告结构与判据

本 APK 使用独立的本地快照，不是通用桥接模块的运行时适配器。
`schema=hp.android.probe.1`，`scope=android_local`。只包含这两个常量及下表的键。
除前三项外，值均为固定枚举。初始值一般为 `UNTESTED`（未测）；`RUNNING` 是暂态，
`UNKNOWN` 是无法判定，`UNAVAILABLE` 是当前入口未提供，`DENIED` 是权限受限，
`FAILED` 表示本次指定条件未通过，并非永久不支持；`YES/NO` 只描述该行命题。
不存在用本机事件替代车机阶段的映射。

|键|结果及限制|
|---|---|
|api / release / abi|Android 环境报告的 API 数字（1–999，否则 0）、点分版本和首选 ABI（固定列表）；其余为 unknown。不读取机型、序列号、网络名、用户标识或精确时间。|
|dev_settings|开发设置 Intent 的 VISIBLE / NOT_VISIBLE / UNKNOWN，不启动设置。|
|java_debugger|本应用 Java 调试器是否附着，YES / NO。|
|adb_pairing|NOT_EXPOSED；本测试无法用普通 Android 应用接口确认无线 ADB 配对服务，不作为实测失败。|
|manager|仅指定的 Shizuku 包，VISIBLE / NOT_VISIBLE / UNKNOWN；不可见不证明未安装。|
|binder|官方 API pingBinder 的 REACHABLE / UNREACHABLE / UNKNOWN。|
|self_grant|只在 Binder 可达时调用 checkSelfPermission。GRANTED / NOT_GRANTED / NOT_EXPOSED（旧版）/ UNKNOWN / UNTESTED，仅本进程客户端。|
|classic_bt|系统声明经典蓝牙且适配器开启才是 YES；也可能 OFF / NEEDED（需本人允许）/ DENIED / UNAVAILABLE / UNKNOWN。|
|discoverable|当前 getScanMode 对应 YES / NO；NEEDED / DENIED / UNKNOWN / UNTESTED。Android 12+ [getScanMode 需要 SCAN 权限](https://developer.android.com/reference/android/bluetooth/BluetoothAdapter#getScanMode())，本应用不调用扫描。|
|rfcomm_api / rfcomm_link|两项公开方法可见为 API_ONLY，否则 NOT_VISIBLE。后者始终 UNTESTED；没有经授权的蓝牙对端。|
|default_wifi|默认网络含 Wi-Fi 传输为 YES；否则 NO / NO_DEFAULT / UNKNOWN / DENIED / UNAVAILABLE，不能推断宝马网络可达。|
|tcp_loopback|PASS 需要绑定回环地址、检查本端口并收到双向指定字节；否则 DENIED / FAILED。INTERNET 权限只供本机 TCP 使用。|
|avc_hw|Android 10+ 在系统标记硬件加速的 AVC 编码器上产出非配置数据才为 PASS；NOT_REPORTED / UNSUITABLE / UNCLASSIFIED（旧系统）/ UNKNOWN / FAILED。|
|avc_output|HW / SW（系统未标为硬编）/ AVC（未分类）/ UNSUITABLE / UNAVAILABLE / FAILED。仅测 320×240、15 fps、400 kbps 的 Flexible YUV420 自有彩条，至多试两个硬编和一个其他编码器；未核实解码或投屏。|
|own_canvas / own_touch|本地 View 绘制或收到抬指事件后 PASS。帧号、坐标和 FPS 不进报告。|
|mic|最多请求 700 ms、44.1 kHz 单声道 PCM；HAS_SAMPLES / SILENT 需至少 100 ms 数据。也可能 UNAVAILABLE / FAILED / DENIED / INTERRUPTED。只用内存缓冲区，非零不等于音质正常。|
|playback|短音播放位置达到完整测试音长度才为 PASS；否则 FAILED / DENIED / INTERRUPTED。请本人确认是否听到，未验证车载音频。|
|lifecycle|STOPPED / RETURNED 只记录同一 Activity 的 onStop → onResume，未验证长时间保活。|

## 构建与核查

Linux，JDK 17/21、Android SDK Platform 35 rev.2、Build Tools 35.0.0、Python 3、
GNU coreutils、zip / unzip、curl。使用已获许可的 SDK，签名密钥置于仓库和交付目录之外。
`build.sh` 仅离线构建。若没有依赖缓存，可用以下命令准备（哈希在 deps.sha256）。

```sh
# 从 diagnostics/android 目录执行，ANDROID_HOME 指向已安装的 SDK
export ANDROID_JAR="$ANDROID_HOME/platforms/android-35/android.jar"
export BT="$ANDROID_HOME/build-tools/35.0.0"
work=$(mktemp -d)
export DEPS="$work/deps" OUT="$work/out" TEST_KEY="$work/test-only.p12"
mkdir -p "$DEPS"
for a in api provider aidl shared; do
    curl --fail --location --output "$DEPS/$a-13.1.5.aar" \
      "https://repo.maven.apache.org/maven2/dev/rikka/shizuku/$a/13.1.5/$a-13.1.5.aar"
done
curl --fail --location --output "$DEPS/annotation-1.3.0.jar" \
  "https://dl.google.com/dl/android/maven2/androidx/annotation/annotation/1.3.0/annotation-1.3.0.jar"
bash build.sh
python3 tests/verify.py "$OUT/HarmonyPlay-AndroidProbe-0.2.0-debug.apk"
```

仅限本地测试签名。不要使用发布密钥或将测试私钥上传。重新生成密钥后，证书及 APK 哈希会改变；
手工打包已明确声明 provider AAR 所需权限、元数据、独立 authority 及跨用户访问保护。
[Shizuku API](https://github.com/RikkaApps/Shizuku-API) 的 api、provider、aidl、shared 均为
13.1.5，MIT 文本随源码及 APK 放在 `assets/Shizuku-API-LICENSE.txt`。AndroidX Annotation
1.3.0 只作编译类路径，不进 APK。未包含管理器、Server 或 HyperCar 代码；已关闭 Sui 自动初始化。

### 本次云端产物

- HarmonyPlay-AndroidProbe-0.2.0-debug.apk，106993 字节；SHA-256 `37095c08da1244856130001d9ab234c1ca6edd471070f25639f91ecd4813e8af`。
- 证书 SHA-256 `a234d47e23da41f75ea55f24d3d37b8fb844556998d8f3d12324ef06fdf3a040`。
- 版本 0.2.0 / 20001，minSdk 24，target/compile 35。JDK 21，SDK 两个 ZIP 与官方索引 SHA-1 相符。apksigner verify --verbose --print-certs：v2、v3 验证通过，单签名；zipalign -c 4 通过。
- tests/verify.py 8/8 通过，覆盖签名、对齐、压缩包及 MIT、入口/权限、Provider 保护、DEX 类、源代码边界和报告结构。最后一类含 10 个 JVM 检查，包括云端主机 TCP 回环。并非 18 个独立平台测试。
- **没有 Android 模拟器、卓易通、Pura X Max 或 BMW 运行证据。** 未验证安装、系统回调、编码器、麦克风、蓝牙数据面、无线 ADB、车机会话或首帧；应用属于本地诊断版，不是 CarPlay 连接包。
