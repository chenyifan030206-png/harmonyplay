# HarmonyPlay / 连测匣：安卓路线修复与鸿蒙 0.2.6 构建交接

范围：只做连接验证、独立本地构建与仅本人 AppTest。不得合并 main、公开发布或以车机投屏应用名义上传诊断版。实际结果在此后追加记录，不填虚构状态。

## A. Android / 卓易通的 HyperCar 控制路由修复

- [独立 GPL 补丁与许可证](../../integrations/hypercar-scoped-route/)，上游固定 `f35a65315201394ed729258f418142fd09825cf9`。在新的分支检查并应用，运行 JUnit，按上游构建说明验证完整 APK；只改原有授权会话的网络路径，不动授权身份。新 gate 仅适用 API 33+（本次容器为 API 36）；Android API 31/32 继续上游原逻辑，不要求或尝试降级。
- 不使用官方发布签名替代品覆盖官方安装；如无法使用对应该应用的已授权签名，只做隔离构建并记录限制，不动原 APK 或配对资料。不要给运行容器增加系统权限。没有兼容且可用的原上游投屏来源时，验证范围止于现有正常授权路径，不宣称可推帧。
- 真实验收：同 Wi-Fi 若仍仅有 IPv4、车端只给 IPv6 链路本地目标，也没有可核验的同目标 IPv4 避让路径，应等待并停止于 ROUTE，不连默认网络。若本接口补齐链路本地源/直连路由，才可发起原先那条控制连接。另核对车端实际首帧。

## B. 原生鸿蒙 LinkProbe 0.2.6（206）

- [原生源码与说明](../../diagnostics/harmonyos/)；与 Android 两套包，互不替代。Android Binder/Shizuku、iAP2/AirPlay/MFi 及其权限未移植至 HAP。原生实际移植的功能是同 Wi-Fi 租约、地址族和同接口直连路由校验、就绪后才打开自有测试端 TCP、回执前复核，台架检测不等于车机会话。Apple/Huawei 项目支持的车型/授权会话接口未确认，本 HAP 不模拟苹果身份。
- Windows DevEco 26.0.1 与 SDK：独立目录打开 `diagnostics/harmonyos`，先运行源码预检，走 `ohpm install --all`、`hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon`。之后才考虑受授权的 Release .app、真实包名和有效签名；不要把旧 203/205 包作为本轮构建产物。
- 产物校对包名 `com.chenyifan.harmonyplay.nativeprobe`、版本 206、原有分层图标与单层启动图、权限和隐私；逐步核对签名、云自检、仅本人邀请测试，留清晰 SHA-256 和状态。源码无签名或 AGC 凭据、真实日志。遵循 [AppTest runbook](https://github.com/chenyifan030206-png/harmonyplay/tree/docs/harmonyos-apptest-release-skill/.agents/skills/harmonyos-apptest-release)，新版要披露主动进入离车模式后仅向用户指定自有电脑发合成图，不作第三方采集。
- 真机先离车测试，确认分别出现 PENDING、READY、TCP_CONNECTED、BENCH_ACK_MATCH，故意切换同手机 Wi-Fi 核实不会跨网络；再驻车用只读观察、真机选项和离线助手收集阶段证据。用户输错私网地址/端口未启动、操作中切换为蜂窝、拒绝系统提示均要明示。不要采集或外发配对码、地址、密钥和原始日志。

云端：Android 新适配器及实际 connector 主机 JUnit 7/7，整包 Gradle wrapper 下载受阻。鸿蒙主机 43 Node + 11 Python，通过实际台架回环、固定网络等待和失效测试，TypeScript 对公开声明核对通过。Linux 缺官方 DevEco CLT，未签名、无安装包、未上传、未核验真机。把这些状态作为本次可重复的起点，不替代 Windows 编译报告。
