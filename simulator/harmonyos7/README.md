# HarmonyPlay · 鸿蒙原生连接模拟 0.2.0
　
一个独立的 ArkTS / ArkUI Stage 项目，面向 Pura X Max 等鸿蒙 7 手机做离线流程验证。包名 `com.chenyifan.harmonyplay.simulator`，不覆盖原 HarmonyPlay Lab，也不依赖 HyperCar、Shizuku 或卓易通。

**这里的“车机”是应用内的虚拟屏幕。** 本版不访问车机、蓝牙、Wi‑Fi 或 Apple CarPlay 协议，不需要给应用授予网络或蓝牙权限。它不能让手机连上宝马。媒体按钮切换演示状态，不播放音频。

## 在应用内操作
1. 打开「HarmonyPlay 连接模拟」，选择「正常连接」，点「开始模拟连接」。
2. 等待出现「找到虚拟车机」，点「确认连接虚拟车机」。在画面上切换「首页」「媒体」，再试超宽屏、16:9 和 4:3。每种画面保持自身纵横比。
3. 点「断开模拟连接」。选择「找不到车机」或「连上后中断」来检查超时和断线提示。失败后可选择「正常连接」再重试。
4. 应用切到后台时结束虚拟会话；切回后可从头开始。点击「查看中文指南」可离线查看上述步骤。

## 构建、安装与证据
- `npm test`：用 Node.js 24 运行与 app 共用的状态机、视口几何和工程约束测试。不是 ArkTS 编译，也不执行 ArkUI。
- `tools/cloud-build.sh doctor`：检查官方构建工具和云运行环境；`tools/cloud-build.sh build` 用已配置的官方 SDK/Hvigor 构建 HAP，绝不自动签名或安装。
- 云端环境实测与鸿蒙安装清单见 [CLOUD_VALIDATION.md](docs/CLOUD_VALIDATION.md)。
- [华为配套版本表](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/deveco-studio-new-features-2601) · [命令行构建与 HDC 流程](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-command-line-building-app/) · [官方模拟器命令行](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-emulator-command-line/)
