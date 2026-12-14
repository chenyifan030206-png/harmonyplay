# HarmonyPlay 0.1.1 Lab

**LAB_BUILD_READY · 已生成未签名 HAP。** 原生 HarmonyOS 手机应用，面向 BMW iDrive 8.5 / MGU 的停车诊断。官方 Empty Ability、标准版及 arm64-v8a 探针版均已通过商业 SDK 编译。还需合法调试签名、手机自检和实车验证。无 APK、转换盒、Root 或车机改装依赖。

## 本轮范围

- ArkUI 六个标签页及离线中文指南，支持蓝牙发现、配对选择、被动 RFCOMM 等待、阶段时间轴、筛选日志、故障标签、参数和历史。手机与车辆的配对确认由系统处理，测试阶段复核目标。
- 只接受选中对端。未接入合法认证和会话实现，最远到 AUTH / AUTH_NOT_IMPLEMENTED。没有 Wi-Fi 交接、实际投屏、媒体或车机触控。
- 有界事件记录、异常恢复、完整 JSON 导出、GitHub Issues 公开摘要、系统资产库和手动重试。实验配置限定仓库、路径、提交、摘要和参数范围。
- [合成测试 #1](https://github.com/chenyifan030206-png/harmonyplay/issues/1) 已通过连接器写入并回读。手机上传仍待验证。

本轮增加 [手机离车自检](docs/PHONE_SELF_TEST.md)、历史配置复测、单变量对照、固定实验索引和 GitHub 内容回读。[修复记录](docs/SOURCE_REVIEW_FIXES.md) 区分主机、模拟和真机证据。协议专项见 [依赖图](docs/PROTOCOL_DEPENDENCY_MAP.md)、[认证边界](docs/AUTH_FEASIBILITY.md) 与 [同车对照](docs/ANDROID_CONTROL.md)。

[中文操作指南](docs/USER_GUIDE_ZH.md) 可在首页直接打开。原生 HAP 不依赖 Shizuku。仅支持 CarPlay 的车辆不能通过 HiCar 建立连接。

## 使用入口

|需要|文档|
|---|---|
|准备构建、生成完整 Commit SHA 和复现测试|[构建恢复、工具链与日志](docs/BUILD_RECOVERY.md)|
|查看 G0–G8 与限制|[停车测试和阻塞项](docs/FIELD_TEST.md)|
|核查源码和许可证|[固定上游版本](UPSTREAM_REVIEW.md) · [原创权利](LICENSE.md)|
|核查权限与 API|[能力矩阵](docs/API_MATRIX.md)|
|测试免编译配置|[参数、回滚及固定样本](docs/CONFIG.md)|
|上传、去重和隐私|[GitHub 设置](docs/GITHUB.md)|

主机测试使用 Node 24，在根目录执行 `node --import ./tests/load.mjs --test tests/host.mjs tests/platform.mjs tests/recovery.mjs tests/config.mjs tests/hicar.mjs tests/guide.mjs`。在干净的 Git 工作区运行 `pwsh -File tools/build-lab.ps1 -Mode Unsigned`，从运行目录 workspace.txt 找到带提交号的独立工程供 DevEco 打开。禁止提交本地签名配置、凭据、车辆材料或私人日志。仅在安全停车状态操作。
