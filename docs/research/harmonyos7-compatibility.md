# HarmonyPlay 0.2.0：HarmonyOS 7 / BMW iD8.5 兼容性结论

**当前配置：`SHIZUKU_START_UNSUPPORTED_IN_CURRENT_ENVIRONMENT`。** 这只判定已观察到的 Pura X Max + 卓易通无线启动路径，不声称所有版本的卓易通都不能提供受授权调试。机主实测：开启原生无线调试没有 Android 配对码，从卓易通内发出的开发者设置跳转打开了鸿蒙宿主设置。没有取得容器内独立、受支持的 Android ADB 入口或标准 Shizuku Server 已运行的证据。不要反复更换配对界面，也不要以 HDC 地址、号码或开关代替 Android ADB。依据：[华为 HDC](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/hdc/)、[Shizuku 用户手册](https://shizuku.rikka.app/guide/setup/)、[卓易通常见问题](https://www.droitong.com/CommonQues.html)。

| 边界 | 已知与尚缺 |
| --- | --- |
| 原生鸿蒙与卓易通 | 原生 HDC 面向鸿蒙应用；兼容容器中的 Android APK 可装、可打开，不自动获得 Android 系统服务及宿主无线能力。未直接控制或扫描容器。 |
| 蓝牙公开 API | [华为 Bluetooth Socket](https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-bluetooth-socket/)提供一般 SPP 接口，并非 CarPlay 认证或会话 API。公开探针的无线状态和 RFCOMM 接口可见性，不能证明车机已建链。 |
| HyperCar 降级 | 通用蓝牙用户确认、网络和系统预装画面来源与 Shizuku 不强绑定的部分可以参考。上游自绘来源仍有 Shizuku 门禁；公开仓库的客户端行为不代表具备可移植的鸿蒙车端授权。HiCar 不是该车机的 Android 预装来源，也不等同于 CarPlay。 |
| 本轮无 Shizuku 台架 | 只验证本应用/浏览器中的画面与触摸及本机 TCP 的编码数据回环。没有向车辆广播、模拟身份、连接或投送。 |
| 合法车端接入条件 | 需要明确受支持的车端入口或获授权的合作设备，以同一目标逐项验证，保持协议边界。CarPlay 与 iAP2 被列在 [Apple 的 MFi 技术清单](https://mfi.apple.com/en/how-it-works.html)，蓝牙 Socket 本身不提供这项能力。没有这项前提，不建立假的协议通道，也不标记 `NO_SHIZUKU_TRANSPORT_READY`。 |

## 放行规则

- `ENVIRONMENT_PROBE_READY`：某端诊断包构建、检查通过，只指可拿来跑该端诊断；包或镜像的状态另列。
- `SHIZUKU_START_UNSUPPORTED`：仅针对上述已测路径的简写；精确原因保留完整状态码。
- `BUILD_BLOCKED`：组件的构建/签名尚缺实际条件，不能把旧包或源码改名成交付安装包。
- `NO_SHIZUKU_TRANSPORT_READY`：必须有受授权的真实接入并实测；主机回环没有达标。
- `CARPLAY_FIRST_FRAME_VERIFIED`：必须直接观察目标车机显示首帧且可与当次会话关联。日志“已发送”不等于车机已显示。无宝马设备时保持未测。

相关源码审计：[Shizuku 架构](shizuku-architecture-audit.md)、[HyperCar 权限依赖矩阵](hypercar-dependency-audit.csv)、[iD8.5 上游核对](bmw-id85-evidence.md)。
