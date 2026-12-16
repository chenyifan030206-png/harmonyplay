# 0.2.8 构建与签名核验

## 原生鸿蒙 0.2.8 / 208：官方构建阻塞

P4 在合并 A/B/C 的独立云端工作树运行 `diagnostics/harmonyos/tools/cloud-build.sh build`，退出码 **3**，第一个错误 `Build prerequisite missing: ohpm`；亦缺 hvigorw、hdc、emulator 和可用 KVM。华为中文官方下载中心实际列出 Linux x86 26.0.1.450 (2.7 GB) 与 SHA/PGP 控件；启动下载后浏览器阻止访问随后非 HTTP(S) 地址，未得到可验证归档。当前机器没有官方 SDK 工具链；不以 OpenHarmony 类型/头文件或主机 C++ 代替 DevEco 编译，不提交冒名 APP。尚未生成 HAP/APP、未签名、未上传/审核 AppTest、未获原生手机 ACK。

- 冻结身份：`com.chenyifan.harmonyplay.nativeprobe`；暂定 versionCode 208，仅在后台同包最高版本号小于 208 时可用。保持已有签名身份。
- [Windows 交接与权限核验](permission-matrix.md#一次性-windows-交接p4-代码集成后不自动执行)：从本执行分支干净检出，使用已有 DevEco Studio 26.0.1.450 Release 官方 SDK；`node tools/stamp-native.mjs` 记录实际输入提交，按文档构建。核验 HAP/APP、libhpbench.so、证书、哈希后，才能走原「仅测试」邀请流程。未签名或仅构建成功不能宣称 AppTest 可安装。
- 已验证范围：主机 Node/Python 回归覆盖路由、生命周期、媒体状态与报告；公共接口类型交叉核验与 C++ 语法检查；真实 HOST IPv4/IPv6 loopback 回执。未在台架真机、卓易通或 BMW 运行。

## Android / 卓易通

详细脱敏构建回执另见 `integrations/hypercar-drive-0.2.8/`。APK 是独立测试签名，不是正式应用市场包。仓库保留源码与构建说明；测试 APK 不公开发布。
