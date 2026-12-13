# HarmonyPlay × HyperCar · 云电脑开发进度

状态：**源码补丁与部分软件仿真通过，整包构建未通过；没有新版 APK/HAP。**
本分支不替换原 HarmonyOS 工程，也不是整包下载页。基于 [HyperCar 固定提交 dab26c9](https://github.com/fw867/hypercar/tree/dab26c9dc12ae57f9f6422b5421d6aab0d9615bc)，补丁和测试按 GPL-3.0 分发，保留上游许可证。不改认证、配对、签名、权限授予或车机固件。

## 本次改了什么

1. 在原画面来源页加入「用手机已有的 CarWith / Car+ / CarLife+ 试投屏」，仅在未授予 Shizuku、尚未选替代来源且检测到已知来源时显示；用户主动选择，连接中不切换，点击时再次核查来源。兼容手机的基础投屏可以不再另装 Shizuku，依赖 Shizuku 的自绘界面、部分仪表及音频能力维持原要求。检测到组件不等于同车出画。Pura X Max／HarmonyOS／卓易通环境尚未验证，不能据此承诺单包支持。
2. Android 硬件转码输出将每个访问单元直接复制到现有 JNI 数据包。配置缓冲仍单独保留；不改帧顺序、关键帧、PTS、画面矩形、传输协议或编解码选择。
3. 增加桌面接收画面仿真。用上游实际矩形适配代码算出参考安全区，覆盖 16:9、超宽、4:3、竖屏、非对称安全区和竖源转超宽，以及 Pura X Max 内外屏尺寸作为输入的 6 个新增组合。软件生成和编码标记帧，解码后逐像素对比；点击测试是通用参考坐标换算，不代表宝马真实触控链路。

## 验证记录

- JVM：504 个包序列化兼容与缓冲所有权案例；26 条运行在主机上的来源状态、编码选型与调度测试。
- 软件接收画面：12 个屏幕组合，60 个参考点击点、48 个区域外拒绝探针；12 个无损模拟帧全部逐像素一致。见 [报告](receiver-geometry-report.json) 与 [截图](receiver-geometry-preview.png)。
- 通用合成访问单元 8/32/128 KiB：**仅 Java 转码包序列化阶段**减少约 49.6% / 49.9% / 50.0% 分配字节。不是整个进程节省，也不是车机帧率或延迟改善。
- Kotlin 转码和可分离的状态代码做了编译及相应主机测试。测试用 Android 15 API 参考和一个常量替身，没在安卓手机或卓易通启动。Compose 整体、App 运行及车机交互未验证。
- 尝试完整 Gradle 构建时，Gradle Wrapper 下载网络不可达；云电脑也没有完整的 Android SDK/NDK 配套，未产出新版整包。

## 继续完整交付

见 [目标设备证据与正式版放行检查](FINAL_CHECK.md)。该装置仍没有目标机实车证据或签名候选包；在 Node.js 上执行 `node --test final-gate.test.mjs` 可回归检查，仓库内现有证据应返回 `FINAL_BLOCKED`。

在已安装 Android SDK/NDK 的 Windows 环境对固定上游应用补丁并构建，先用软件接收端验证首次操作、断连恢复、触控和音画，再在 Pura X Max 停车复测帮助者依赖与实际功能。将签名、完整安装、首次连接、出画、触控和音频分别记结果。只有通过的安装包才放 GitHub 并给出适用范围；旧离车测试 APK 不作为这个版本交付。若系统没有兼容来源，须明确单安装包尚不可用，不把权限提示当成真正合并。

## 本地复查

在固定上游干净工作树中运行 `git apply --check 路径/hypercar-dab26c9-single-install.patch` 后应用补丁。主机复跑用 `bash run-host.sh <已应用补丁的上游目录> <依赖目录> <输出目录>`。依赖：JDK 21、Python/Pillow、FFmpeg/libx264rgb；Maven 依赖包含 Kotlin compiler-embeddable/stdlib/script-runtime/daemon-embeddable 2.0.21、Kotlin reflect 1.6.10、coroutines-core-jvm 1.6.4、Trove4j 1.0.20200330、JetBrains annotations 13.0、JUnit 4.13.2、Hamcrest core 1.3、Robolectric android-all 15-robolectric-12650502。Android App 的构建仍按上游 Gradle/SDK/NDK 要求。
