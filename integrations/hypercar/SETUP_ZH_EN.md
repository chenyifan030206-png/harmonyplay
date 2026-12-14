# HyperCar + Shizuku 操作指南 / Setup & parked test guide

**目标 / Target:** Huawei Pura X Max (HarmonyOS 7) + BMW iDrive 8.5 or later, with wireless CarPlay. This guide covers the official Android setup and the checks needed before attempting it through 卓易通. It is not a claim of support for this device.

## 中文

### 先认清是哪一种安装包

- **HarmonyPlay 原生 HAP：** 不用 Shizuku。现有原生版能查看系统 HiCar 状态、做蓝牙和连接诊断，不会把仅支持无线 CarPlay 的宝马变成 HiCar 车机。
- **HarmonyPlay-ZhuoYiTong-0.2.0.apk：** Windows 桌面已有的卓易通测试包；能做外接屏、窗口流畅度测试，已通过安卓模拟器安装。它只是兼容性测试工具，不含 HyperCar 或 Shizuku，也不能替代车机投屏。
- **HyperCar Android + Shizuku：** 这是要验证的真正投屏组合。上游要求 arm64-v8a、Android 12 或更新版本；兼容的原生安卓手机按下节操作。Pura X Max 上能打开卓易通里的 APK，只证明安装/启动；还要看 Shizuku 能否正常启动并被 HyperCar 识别，不能跳过这关。

### 兼容安卓手机：首次设置

1. 从 [HyperCar 官方发布页](https://github.com/fw867/hypercar/releases)和 [Shizuku 官方发布页](https://github.com/RikkaApps/Shizuku/releases)获取两款应用。首次配置在停车状态，用可信 Wi-Fi，手机蓝牙打开。不要使用来源不明的整合 APK。
2. 进入安卓系统「开发者选项」，打开「无线调试」。若没看到开发者选项，先按手机厂商说明启用。**这里指 Android 的无线调试**，不是鸿蒙开发者选项中的调试功能，也不是车机蓝牙配对。
3. 打开 Shizuku，在无线调试启动方式中点「配对」。回到 Android 系统「无线调试」，选择「使用配对码配对设备」，把屏幕上的配对码填到 **Shizuku 通知**里。回 Shizuku 点「启动」，确认状态为运行中。不需要把配对码发给任何人。
4. 打开 HyperCar，选择「自绘车机 UI」。按应用提示允许附近设备及需要的通知权限，并在 Shizuku 提示上只给自己确认来源的 HyperCar 授权。**两项都要满足：Shizuku 正在运行，HyperCar 已获得授权。** 如果权限被拒，回 Shizuku 的授权管理检查。你只有 HiCar，不用选择 CarWith、Car+ 或 CarLife+。
5. 确认前置条件都满足后，在车辆原厂菜单进入「移动设备」/「连接新设备」，选择 Apple CarPlay（具体名称随 iDrive 版本变化），并按手机和车机上的配对提示确认。HyperCar 上按当前版的启动连接提示操作，等待车机真正出现自绘画面。蓝牙只配上、车机只列出手机、或只显示「启用 CarPlay」，均不算成功。
6. 平时车机重连前先看 Shizuku 是否仍在运行；手机重启后通常要重新启动 Shizuku，无须重复首次配对，除非配对记录已经丢失。不再使用时可撤销 HyperCar 的 Shizuku 授权、关闭无线调试。遇到 Shizuku 配对通知不出现，先检查无线调试、Wi-Fi 和通知，再重新打开系统配对页。

### 你的 Pura X Max：只做一轮有结论的停车测试

这不是从头测试 HyperCar 方案，而是确定**你的手机是否能接上那条已知路径**。华为说明桌面文件管理中的本地 APK 可尝试交卓易通安装，具体应用支持以实际显示为准。按以下顺序做，前一项不过就不用进车机继续尝试：

| 检查点 | 通过的证据 / 应该记录什么 |
| --- | --- |
| ① 兼容层启动 | 卓易通实际装好并打开正式 HyperCar 与 Shizuku。若安装被拒，记精确报错即可。 |
| ② 服务实际可用 | 手机环境提供真正可用的 Android 无线调试入口；Shizuku 显示正在运行，HyperCar 同时显示权限已获准。缺任一项就停在这里，不要用鸿蒙 USB/HDC、HiCar 或重置车机来替代。两个图标都能打开不算通过。 |
| ③ 宝马出画 | 停车；用车机原厂菜单配对，记录首次出画、声音输出和车机支持的触控/旋钮响应。原生 HiCar 或普通蓝牙音乐不是 CarPlay。 |
| ④ 稳定性 | 停车时看 2 分钟导航/音频是否卡顿或中断，再做两次断开后回连。只记录可重复的现象；软件的 10 秒绘制测试不代表车机延迟。 |

回报一行就够：**手机系统 / 卓易通版本 / HyperCar 版本 / Shizuku 是否运行并已授权 / 车机版本 / 最后通过哪一项 / 屏幕错误原文**。不要附配对码、VIN、蓝牙地址、Wi-Fi 信息、路线或原始日志。官方安卓路径已经有机型实测报告，但 [HyperCar #23](https://github.com/fw867/hypercar/issues/23) 的华为设备为 Mate 60、鸿蒙 4.2（Android 12），不能拿来代替 Pura X Max / 鸿蒙 7 的验证。

## English

### Know which app you have

- **Native HarmonyPlay HAP:** does not use Shizuku. It can inspect system HiCar status and run connection diagnostics. HiCar is not CarPlay.
- **HarmonyPlay-ZhuoYiTong-0.2.0.apk:** the compatibility test package on the Windows desktop. It tests external displays and local draw timing; it neither contains HyperCar/Shizuku nor projects to BMW CarPlay.
- **HyperCar for Android + Shizuku:** the combination to validate. Upstream requires an arm64-v8a phone on Android 12 or later. Starting Android APKs in 卓易通 is not proof that they can access the required system capabilities.

### First-time setup on a compatible Android phone

1. Get both apps from their official release pages linked above. Park the car, use trusted Wi-Fi, and enable Bluetooth. Only use a build whose source you recognize.
2. Enable **Wireless debugging** in Android's Developer options. HarmonyOS debugging and the vehicle's Bluetooth pairing menu do not replace Android wireless debugging.
3. Open Shizuku and start pairing. In Android **Wireless debugging**, choose to pair with a code, then enter that code in the Shizuku notification. Return to Shizuku, tap **Start**, and check that the service is running. Keep the code private.
4. In HyperCar, choose the app-rendered interface (**自绘车机 UI**). Grant the permissions requested for that flow and explicitly authorize the trusted HyperCar app in Shizuku. Confirm both **service running** and **HyperCar authorized**. Do not select CarWith, Car+, or CarLife+ if your phone lacks those sources.
5. From the parked BMW's infotainment system, open its mobile-device menu, add a new device with **Apple CarPlay** (labels vary), and follow its on-screen pairing confirmations and HyperCar's connection prompt. Wait for a real picture; Bluetooth pairing by itself does not count.
6. After rebooting the phone, start Shizuku again as needed. Repeat pairing only if the existing debugging pairing is gone. If the pairing notification is missing, check Wi-Fi, wireless debugging, and notifications before reopening the Android pairing screen. Revoke the app's grant and turn off wireless debugging when you no longer use it.

### One parked acceptance run for Pura X Max

1. Install and open the original apps in 卓易通 if it accepts them. Record the exact error if either cannot open.
2. Confirm a real Android wireless-debugging path, a running Shizuku service, and an authorization visible in HyperCar. **Stop here if any is unavailable.** A native HarmonyOS debug switch, HiCar, and two working app icons are not equivalents.
3. Using the vehicle's own menus, verify first picture, audio output, and any supported touchscreen or controller input. Simple Bluetooth audio and a pairing confirmation are not CarPlay.
4. Look for interruptions during two minutes of parked playback/navigation, then verify two reconnects. The compatibility APK's draw-timing metric cannot establish vehicle display latency.

Report the phone OS, 卓易通, HyperCar and iDrive versions, Shizuku running/authorization status, the last step passed, and the exact error message if any. Do not share pairing codes, vehicle/device identifiers, network details, private routes, or raw logs.

**Primary references:** [HyperCar README](https://github.com/fw867/hypercar), [HyperCar installation/permissions](https://github.com/fw867/hypercar/blob/main/docs/BUILD.md), [Shizuku 中文手册](https://shizuku.rikka.app/zh-hans/guide/setup/) / [English manual](https://shizuku.rikka.app/guide/setup/), [Huawei app installation support](https://consumer.huawei.com/cn/support/content/zh-cn16061787/), [Pura X Max specifications](https://consumer.huawei.com/cn/phones/pura-x-max/specs/).
