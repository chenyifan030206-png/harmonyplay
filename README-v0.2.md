# HarmonyPlay 0.2.0 技术验证版

本轮在独立分支加了双端探针、Shizuku 审计和无 Shizuku 的**本机台架**。它不是宝马 CarPlay 安装包。现有根目录原生工程、诊断功能、测试和 Issue 上传源码沿用基线，未将新探针替换到旧包里。

- [Shizuku 源码审计](docs/research/shizuku-architecture-audit.md)
- [HyperCar 权限依赖矩阵](docs/research/hypercar-dependency-audit.csv)
- [HarmonyOS 7 兼容性](docs/research/harmonyos7-compatibility.md) · [宝马 iD8.5 上游证据](docs/research/bmw-id85-evidence.md) · [版本与许可证](docs/research/v0.2-provenance.md)
- [Android 探针](diagnostics/android/) · [鸿蒙原生探针](diagnostics/harmonyos/)
- [自动化测试与构建状态](docs/testing/v0.2-validation.md) · [双端及实车验收](docs/testing/v0.2-field-guide.md)
- [能力桥与隐私处理](experiments/harmonyplay-v0.2/bridge/README.md) · [本机彩条演示](experiments/harmonyplay-v0.2/bench/index.html)

当前配置的 Shizuku 启动标记为 `SHIZUKU_START_UNSUPPORTED_IN_CURRENT_ENVIRONMENT`，只适用于已测的 HDC 跳转路径。台架事件与车端事件分开：没有建立宝马协议会话，未测试车机首帧。只有找到可用且明确获授权的真实车端接口，才进入驻车实车阶段。
