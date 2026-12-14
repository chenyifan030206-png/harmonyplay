# 鸿蒙 7 / 卓易通的 Shizuku 兼容性判定

**结论：原生鸿蒙的无线 HDC 入口不能完成 Android Shizuku 配对。** 在桌面设备 SDK 安装成功与否、手机有无无线调试 IP 端口，都不改变这条边界。本记录不包含手机或车机标识、配对码和日志。

| 层级 | 能力及放行证据 | 不可混淆 |
| --- | --- | --- |
| 鸿蒙宿主调试 | [华为开发者模式说明](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/ide-developer-mode/)说明以设备 IP 和端口由 DevEco/HDC 调试 HarmonyOS 应用。 | 不是 Android ADB 配对服务。HDC 连接成功不是卓易通 ADB 就绪。 |
| Android 环境启动 | [Android ADB](https://developer.android.com/tools/adb) 与 [Shizuku 手册](https://shizuku.rikka.app/zh-hans/guide/setup/)说明系统提供的无线配对入口；官方 USB 方式也需要该 Android 环境明确暴露并授权 ADB，不靠鸿蒙 HDC。 | Android APK 可安装、Android API 版本信息可读、Shizuku 主界面能打开，均不是服务运行证据。 |
| HyperCar 正式授权 | 以 [固定源码](https://github.com/fw867/hypercar/blob/dab26c9dc12ae57f9f6422b5421d6aab0d9615bc/app/src/main/java/io/github/hypercar/shizuku/ShizukuTools.kt#L71-L104)为基准：HyperCar 要收到在线 Android Binder，并从服务拿到本应用已授权的结果。 | 打开 APK、看到配对窗口、仅有 UI 标记为绿色，都不能替代真实授权。 |
| 实际画面功能 | [HyperCar 画面来源说明](https://github.com/fw867/hypercar#手机要求与画面来源)列出自绘 UI 的 Shizuku 前提，部分系统自带画面来源有无 Shizuku 的基础路径。自绘验证还要看到真实画面、画面更新及预期控制。 | Binder 已授权不证明 Android 虚拟显示、跨应用交互、音频或蓝牙/Wi-Fi 在卓易通可用；更不证明车机已配对。 |

## 可复查的证据
- Pura X Max 当前实测点：原生鸿蒙设置开启无线调试，没有出现 Android 配对码；这符合 HDC 路径，不说明 Shizuku 安装损坏。卓易通内是否有独立受支持的 adb 入口尚未在该手机上核实；[卓易通公开 FAQ](https://www.droitong.com/CommonQues.html)未查到此项支持。
- [Mika #150](https://github.com/wangzan101/Mika/issues/150)是一份 HarmonyOS 7 + 卓易通的另一机型（Mate 70）、另一应用的原始实测报告：容器内没有可打开的 Android 调试入口。它提供旁证，不是 Pura X Max 的结果。HyperCar 的 [BMW iDrive 8.5 报告 #23](https://github.com/fw867/hypercar/issues/23)涉及 Mate 60、HarmonyOS 4.2/Android 12，不可作为 HarmonyOS 7 成功的证据。
- HyperCar 固定版本虽然有 [应用自有虚拟显示的首页回退](https://github.com/fw867/hypercar/blob/dab26c9dc12ae57f9f6422b5421d6aab0d9615bc/app/src/main/java/io/github/hypercar/carui/CarUiCaster.kt#L632-L667)，但自绘来源的[前置条件](https://github.com/fw867/hypercar/blob/dab26c9dc12ae57f9f6422b5421d6aab0d9615bc/app/src/main/java/io/github/hypercar/session/StartupReadiness.kt#L25-L45)仍要求 Shizuku；这是内部渲染回退，不等于 Shizuku-free 车联方案。

## 决策与验证
1. 离车检查：在卓易通内打开 Shizuku，点「配对」后的「开发者选项」（或相应入口）。记录究竟进入容器的 Android 设置、回到鸿蒙设置，还是没反应。只记录结果和版本，不记录配对码、地址、序列号。
2. 只有卓易通查到明确支持的 Android 无线调试或 USB ADB 入口，才按该平台及 Shizuku 官方流程继续。确认 Shizuku 显示运行、HyperCar 实际获授权，再分别核对应用自有画面、虚拟显示、投屏交互和媒体能力；全部都不能从一个“已运行”标记推断。
3. 若没有容器 Android 调试入口，不再重装 Shizuku、试填鸿蒙端口或换准入工具。将此配置记录为“没有已验证的受支持启动路径”。需要对照时，在独立的受支持 Android 环境用官方方式验证 Shizuku/HyperCar，不能把结果记为鸿蒙兼容。若要在鸿蒙 7 继续开发，独立做原生 Android-free / Shizuku-free 的自有内容和模拟链路，视公开能力和合作授权再确定合法车端通道。
4. 只有自有手机和自有车机在停车状态实际连接后，才能分别报告画面、触控、声音和重连。在只有 HiCar 的手机和只支持无线 CarPlay 的车机之间，[HiCar 的官方前提](https://consumer.huawei.com/cn/support/content/zh-cn16109909/)不成立，不能把它作为 HyperCar 现成画面来源。原生模拟源码与 DevEco 构建解决的是另一条问题。
