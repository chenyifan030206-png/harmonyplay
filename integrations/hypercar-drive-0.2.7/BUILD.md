# Android 云端构建回执 · 2026-12-16

**LinkProbe Drive Lab 0.2.7.1（20701）**，独立实验包。应用源提交 [bbe4fe9](https://github.com/chenyifan030206-png/harmonyplay/commit/bbe4fe97ef330c336cf6b66472cd5bba732aa9b8)。人工确认驻车后测试；[中文步骤与诊断解释](README.md#驻车验收顺序)。

| 核验项 | 结果 |
|---|---|
| 上游 | fw867/hypercar `7cedbc82472d970ce42202c85f46a423f4e27489`，0.1.0.699 / 10795 |
| 全量补丁 | `7b67818e5a3ed37eebc3642cca34c3ab6d4477ae7406993a5b46ddd80ff02fc3`，25 个文件，+997 / −49 |
| 完整对应源码 ZIP | `LinkProbe-Drive-0.2.7.1-source.zip`，4,885,693 字节，SHA-256 `e779d5693df3a6fb4c11edba8f1c4fdc0289fb352ef52324a0d5fdda75054ab5` |
| 输入一致性 | 对照空白构建目录应用补丁，878 个源码文件逐个核对；ZIP 额外提供修改说明与对应补丁，包含 GPL 许可证 |
| 工具 | Linux 云端，Temurin 17、Gradle 8.10.2、SDK 35、NDK r27c，Cargo locked 交叉编译 |
| Android 应用 | `io.github.harmonyplay.linkprobe.drive`，ARM64，minSdk 31 / targetSdk 34 / compileSdk 35 |
| APK | 77,550,432 字节，SHA-256 `3d7ce5b78d2670658683136a7e122c2e94c500e609e67f5110e86f7a06718965` |
| 签名 | APK Signature Scheme v2 验证通过，全新测试证书，不是正式签名或上游密钥 |
| Rust | `libhypercar_core.so` 与构建输入完全一致，SHA-256 `697ee3779f077529bc192035e169d8f21269b224cefaf2a189caa44b06d7963c` |
| 认证资源 | 两份公开 CA 资源与固定上游一致；未在 APK 中发现私钥容器 |
| Gradle | `:app:assembleDebug`、`:app:testDebugUnitTest` 完成。269 组，2,823 项通过，0 失败 / 0 错误 / 0 跳过 |

## 复核命令

在 [README](README.md) 的干净克隆中应用补丁、构建原生库和 APK 后，运行全量单测。再把解压的 Android Build Tools 目录传给 [复核脚本](verify_debug_build.py)。要求源码仍在固定上游提交上，工作区仅应用该补丁，保留原始 LF 行尾。独立重新签名后 APK 摘要会变化，不能据此宣称二进制可逐字复现。

```sh
bash ./gradlew :app:assembleDebug :app:testDebugUnitTest
python3 ../verify_debug_build.py . "$ANDROID_HOME/build-tools/35.0.0"
```

## 重点测试是全量测试的子集

| 测试类 | 数量 |
|---|---:|
| ParkedSessionTest：目标身份、档案、IPv4 备选证据、手动门禁、提示过期和摘要脱敏 | 8 |
| ScopedControlRouteTest：同接口、源地址、直连路由、路由迟到、取消与换网 | 7 |
| StartupReadinessTest | 12 |
| AmapNotificationParserTest | 21 |
| NotificationTripTest | 3 |
| AppLanguageResourcesTest | 1 |
| 合计 | 52 |

以上 52 项已在真实 Android Gradle 工程中运行，不与早期外围替身验证重复累加。单测使用合成场景，不是模拟器或实车视频证明。

**未验证：** 鸿蒙 7.0 的卓易通安装与 Android 权限桥、同网 IPv6/IPv4 可达、BMW 握手与 RECORD、私有显示、H.264 输出、车端首帧、真实导航通知和实际出声。本轮没有在云端连接车辆，未发布公开二进制，未上传 AppTest，也未更新原生鸿蒙安装包。
