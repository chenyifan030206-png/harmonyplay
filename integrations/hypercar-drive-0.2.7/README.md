# LinkProbe Drive Lab 0.2.7.1 | BMW 驻车联调

这是 **Android ARM64 实验包的源代码补丁**。在卓易通中沿用 HyperCar 实际的 RFCOMM、iAP2、车载 Wi-Fi、AirPlay 控制和 Rust 媒体引擎。不是原生鸿蒙 HAP，不能传进鸿蒙 AppTest，不代表已在真机或宝马车屏运行成功。没有替换或删除原生连测匣 0.2.6。没有改动认证、证书验证或原有配对确认步骤。

- 独立包名 `io.github.harmonyplay.linkprobe.drive`，版本 `0.2.7.1`，版本号 `20701`。不覆盖原版配置；上游更新检查停用。
- 基于 [fw867/hypercar 0.1.0.699](https://github.com/fw867/hypercar/tree/7cedbc82472d970ce42202c85f46a423f4e27489)（10795），许可证 [GPL v3](LICENSE)。2026-12-16 修改。保留上游版权、许可证、源文件与构建说明。本项目不代表上游、车厂、手机厂商或 Apple。不得把实验包称为这些厂商的正式软件。
- 补丁 [hypercar-7cedbc8-linkprobe.patch](hypercar-7cedbc8-linkprobe.patch)，SHA-256：`7b67818e5a3ed37eebc3642cca34c3ab6d4477ae7406993a5b46ddd80ff02fc3`。补丁中包含新增及修改源文件。对应完整源码可用下方命令复原；分发本实验二进制时需同时提供含上游和修改内容的完整对应源码、构建脚本和许可文本，不应只附补丁。
- 新增的“驻车卡片”不要求 Shizuku、系统 CarLife+ 或 CarWith，不把 HiCar 当作其中任一软件。上游其他画面来源的权限要求没有改变。

## 驻车验收顺序

1. **先在安全地点驻车。** 原版 HyperCar 结束连接并关闭待机监听，避免两个应用争用同一蓝牙服务。不需要卸载或删除旧配对。用此前运行 HyperCar 的同一 Android 环境安装本包。若系统不允许安装，不绕过系统控制。
2. 开启蓝牙、Wi-Fi 和系统定位服务，按引导授予附近设备及普通通知权限。Android 12 还需定位权限。新包可能再次弹出网络授权，核对目标后确认。首次只使用“驻车卡片”；不要为了这条路径授予电话、通话记录、联系人、麦克风、悬浮窗或 Shizuku。上游的其他可选功能仍有相关声明。
3. 在「我的车机」选已配对的本车，硬件档案选 **BMW ID9 / IDC23**。这是 HyperCar 的档案名称，不是要求更改 iDrive 版本。车机端选 Apple CarPlay 并允许本机连接。画面来源明确选择「驻车卡片」，手动启动。先不要开导航或选音频。等待完整的一轮连接，按手机和车机提示确认。
4. **先看车屏。** 应能看见“连测匣 / 导航提示”，没有真实的可读提示时显示等待。如果车端没显示，不要把手机上的连接成功、编码完成或原有蓝牙音乐记为投屏成功。
5. **音乐独立核验。** 先暂停蓝牙音乐，调低音量。在手机按「选择一首音乐并发送到本车」，选一首可访问、未加密的本地音频（优先普通双声道 MP3/AAC）。验证从本车会话发声、有无卡顿，再按「停止音乐」核实声音随之停止。该按钮从本地编码出首帧后才可用，不保证接收端已经显示。没有系统混音、其他播放器音频、DRM 音频或播放列表接管。
6. **导航独立核验。** 可选授权 Android「通知使用权」，其访问范围比“允许发送普通通知”更广。若不愿授权，跳过；不影响连接与本地歌曲。需同一 Android 容器内的高德地图或 Google 地图发出新的、可解析的持续导航通知。驻车预览即可，不要边开车边测。仅显示下一转向、距离等简要提示，不是整张地图，不接管车机输入。鸿蒙原生地图通知不一定传入卓易通。结束后可撤销通知使用权。
7. 按「预览本次脱敏诊断」，核对内容后按「只复制上方摘要」。只需反馈此摘要，并补三项：车屏出现卡片了吗？所选歌曲是否随按钮启停？有真实转向提示吗？不要上传原始日志、设备标识、位置、热点、配对码、证书或通知截图。再次连接会开启新一轮摘要。测试完成手动断开。

## 结果怎么判断

| 摘要或现象 | 含义和下一步 |
|---|---|
| NO_CURRENT_ATTEMPT / 仍见原生 0.2.6 的八项 UNTESTED | 先核实实验包、画面源和明确选择的已配对目标；不是车机拒绝的证据。 |
| IAP2_STARTED / IAP2_PARAMETERS | 蓝牙会话或已获得参数；还不是完整投屏。 |
| WIFI_BOUND + v6_link_local:MISSING_SOURCE | 该 Wi-Fi 缺可用的 IPv6 链路本地源。等待路由更新或受验证的同服务 IPv4；若两者都没有，不能由应用凭空补出。 |
| MISSING_LINK / SCOPE_MISMATCH / NO_ON_LINK_ROUTE | 接口信息缺失、区域不一致或无直连路由。READY 只指发起连接的条件，不是对端响应。 |
| WAITING_EXPLICIT_ENDPOINT | 尚未收到地址和服务端口，等待本轮明确的邀请或服务，不试探备用端口。 |
| RECORD / CONTROL_READY / TARGET_UNVERIFIED | 分别为协议记录事件、控制会话就绪、接收端身份无法与目标相符。身份不符停止送入画面或音频。 |
| DISPLAY_UNAVAILABLE / AUDIO_UNAVAILABLE | 检查容器是否提供私有显示、硬编码、文件选择和解码能力。可先换一首简单的 MP3，切勿授予多余权限。 |
| CANVAS_DRAWN / FRAME_ENCODED / VIDEO_WRITTEN | 分别为本地绘制、编码输出、发送端视频管线的写入事件。不能代替车屏实际显示。 |
| NAV_CUE / PCM_SUBMITTED / AUDIO_SIGNAL_PACKET | 是独立的本地提示绘制、PCM 提交和音频管线信号事件；都不代表车端已播出。 |

摘要不包含原始地址、路名、通知、文件名或原始日志，车端画面/声音都保持 UNKNOWN，待测试者确认。停留在更早阶段时，下游没有记录是正常现象。

## 为什么采用这条链路

- 旧版原生 0.2.6 未接入完整的车机协议栈。历史 Android 路径已经有车机进站、iAP2 证书与签名校验、热点参数及 Wi-Fi 绑定；当时只有 IPv4，本轮车机控制端点却是 IPv6 链路本地地址，五次出现 ENETUNREACH。无证据说明一定是 Shizuku、网络密码、手机硬件或卓易通中的某一方导致。这里不包含用户原日志。
- [0.1.0.691](https://github.com/fw867/hypercar/tree/02b52ad3739263a907fd4f1e707859cfb6c828ac)、[0.1.0.697](https://github.com/fw867/hypercar/tree/f35a65315201394ed729258f418142fd09825cf9) 与 [0.1.0.699 的 HeadUnitProfile.kt](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/java/io/github/hypercar/headunit/HeadUnitProfile.kt#L211-L304) 的两份 BMW 档案取值一致。[上游硬件对照](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/README.md#L43-L61) 把 MGU-55/86 放在 ID7–ID8.5，把 IDC23 放在 ID9。旧日志使用前者却识别到 IDC23。ID9 关闭旧式 EA 和传输标识，允许出站 iAP2 并使用 [ID9 屏幕与 HID 的会话启动顺序](https://github.com/fw867/hypercar/blob/7cedbc82472d970ce42202c85f46a423f4e27489/rust-core/src/airplay.rs#L930-L1060)。新安装默认 ID9，保留手选；识别到 IDC23 而选择 MGU 时提示，不静默改档。档案变化不能补出 IPv6。
- 从 #7 的受限控制路径扩展到两个档案。Android 13+ 面对链路本地端点时，BoundControlRoute 读取已绑定 [Network](https://developer.android.com/reference/android/net/Network) 的 [LinkProperties](https://developer.android.com/reference/android/net/LinkProperties)，检查接口、源地址和非默认直连路由。利用链路事件和有限轮询，在原本的 8 秒端点重试预算内重查，换网或会话失效取消。保留上游的方向频率失败后全频搜索。Android 12/12L 保留上游行为。
- 只使用本轮已核验的明确端点，或受约束的同服务 IPv4 更新：有控制邀请时以邀请地址为准；没有邀请时，mDNS 备选必须由绑定网络返回、服务类型和机型匹配、同一服务同时拥有已知地址与 IPv4、响应源是该 IPv4，且明确端口及直连路由均有效。地址证据不是认证，后续配对及凭证校验仍需正常通过。补丁不猜网关或端口，不换蜂窝网络，不禁用系统安全功能。
- 经本轮接收端身份和会话所有者检查后，使用 [DisplayManager](https://developer.android.com/reference/android/hardware/display/DisplayManager) 的私有 OWN_CONTENT_ONLY 显示、Presentation、自绘页面、上游 SpikeCaster 和 Rust 媒体链。驻车卡片的协商参数和编码输出统一用 H.264；忽略车机的语音助手、麦克风、媒体按键与 UI 控制回调。仅用户授权后处理高德或 Google 地图的 [持续导航通知](https://developer.android.com/reference/android/service/notification/NotificationListenerService)，清除撤销或超过 15 秒的提示。单曲经系统选择器、[MediaExtractor](https://developer.android.com/reference/android/media/MediaExtractor)、MediaCodec 解码至 16 位单/双声道 PCM，按采样时钟分块提交。停止、换会话或接收端收回音频资源时不续送旧文件。

## 复现

```sh
# 在本目录运行。完整源码包已打好补丁，可跳过下面 clone/apply。
patch="$PWD/hypercar-7cedbc8-linkprobe.patch"
echo '7b67818e5a3ed37eebc3642cca34c3ab6d4477ae7406993a5b46ddd80ff02fc3  hypercar-7cedbc8-linkprobe.patch' | sha256sum -c -
git clone https://github.com/fw867/hypercar.git linkprobe-drive
cd linkprobe-drive
git checkout --detach 7cedbc82472d970ce42202c85f46a423f4e27489
git apply --check "$patch"
git apply "$patch"
git diff --check
```

在源码根目录，准备 JDK 17、Android SDK 35、Build Tools 34/35、NDK r27c、Rust 与 cargo-ndk。使用独立的本机测试签名，不需要原作者或鸿蒙签名。

```sh
rustup target add aarch64-linux-android
(cd rust-core && cargo ndk -t arm64-v8a -o ../app/src/main/jniLibs build --release --locked)
bash ./gradlew :app:assembleDebug
bash ./gradlew :app:testDebugUnitTest \
  --tests io.github.hypercar.session.ParkedSessionTest \
  --tests io.github.hypercar.session.ScopedControlRouteTest \
  --tests io.github.hypercar.session.StartupReadinessTest \
  --tests io.github.hypercar.navigation.AmapNotificationParserTest \
  --tests io.github.hypercar.navigation.NotificationTripTest \
  --tests io.github.hypercar.AppLanguageResourcesTest
```

主机先行核验：Kotlin 2.0.21 / JVM 17、API 35 声明，以上六组共 52 项 JUnit 通过（含 8 项新增场景及 7 项路由测试）。这次先行检查用两个外围模型/常量替身，不等同 Gradle 整包测试。无云端可控的鸿蒙手机、卓易通实机或 BMW；真机安装、真实 IPv6/IPv4 交接、车机认证、显示、导航和声音均需驻车验证。

## Parked-only quick start

This is an independent ARM64 Android test build, not a HarmonyOS HAP. Stop the original listener, select the paired vehicle and BMW ID9 for IDC23, choose **Parked cards**, and start manually. Confirm pairing and Wi-Fi on both devices. Check that the dashboard appears on the vehicle first. Play one unencrypted local audio document, then test optional fresh Amap or Google Maps notifications in the same Android container. Turn cues are not a full map. Keep the vehicle parked; do not use this build as a driving aid. Share only the previewed summary, not raw logs. Display and audio must be confirmed at the receiver.
