# HarmonyPlay 0.2.8 · P0 基线核验

- 冻结规范 Draft PR #9，远端 head `093a76f6066155fbc349e6a67885c192661b0dc5`、base `d43acb4cef35cd198e71063018c4d693027e6872`（PR #8）。本执行分支以精确 head 派生。
- Android 上游 `fw867/hypercar` .699，`7cedbc82472d970ce42202c85f46a423f4e27489`。从规划提交读回补丁并复算 SHA‑256 `7b67818e5a3ed37eebc3642cca34c3ab6d4477ae7406993a5b46ddd80ff02fc3`。Linux 干净检出后 `git apply --check`、应用及 `git diff --check` 均成功，25 路径变更；上游 LICENSE 为 GPLv3。不移植/更改认证、身份、确认。上一份 APK SHA‑256 为 `3d7ce5b78d2670658683136a7e122c2e94c500e609e67f5110e86f7a06718965`，仅为过去的验证记录。
- Android 实际入口：`session/HyperCarRepo.kt` 已使用单调时钟与连接状态，并调用 `net/BoundControlRoute.kt`；`net/WifiJoiner.kt`、`net/WifiJoinDiagnostics.kt` 和链路属性回调提供网络观察。档案位于 `headunit/HeadUnitProfile.kt`；`session/ScopedControlRouteTest.kt`、`session/ParkedSessionTest.kt` 存在。驻车媒体受显式已配对目标与既有会话约束，保留限制。
- 原生：与 PR #7 的 `9bb2465fbdc311f568d52f62bdd98e01bf75b63b` 比对，`WifiHandoff.ets`、`LinkFamily.ts`、`NativeProbes.ets`、`AudioCheck.ets`、`Codec.ets`、`HandoffPanel.ets`、`Index.ets`、`ets/EntryAbility.ets`、模块声明、AppScope、build-profile 的 Git blob 均一致。原生身份 `com.chenyifan.harmonyplay.nativeprobe` / 206，target 26.0.1、兼容 6.1.1(24)，SDK 精确发行版由 P2/P4 验证。路由判断在 `LinkFamily.ts`，当前出站 `WifiHandoff.open` 仅 IPv4；`Codec.ets` 当前返回 NOT_QUERIED。EntryAbility 已有前台/后台/销毁停机钩子。原生声明仅四项既有权限。
- 私有 19:17 记录已读，实际为 HyperCar .691 而非 0.2.7.1；含 IDC23 和 ENETUNREACH。冻结证据说明蓝牙前段可工作，IPv6 控制连接未成功；不能推断 Shizuku 根因或宣称车端授权/媒体已通过。无 0.2.7.1 新日志；原始日志不入仓。
- 云端 P0 已真实核验 Git 源码恢复。此刻系统默认 OpenJDK 21；JDK 17、SDK 35、r27c、Gradle 8.10.2 为 Android 复现版本，须独立验证当前工具路径。官方 DevEco 命令行工具、签名身份与 AppTest 端最新版本号尚未验证；没有云端真机或 BMW。
