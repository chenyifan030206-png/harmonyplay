# 0.1.0 历史记录

当前工程请使用 [0.1.1 构建恢复](BUILD_RECOVERY.md)。以下说明只适用于旧提交。

## 环境和复现

2026-12-13，Windows，PowerShell 7.7.0、Git 2.54.0.windows.1、Node 24.x、独立 TypeScript 5.9.3。已检查 PATH、常见安装目录、注册表和各本地盘 hvigorw.bat。未发现可用 DevEco Studio、商业 SDK、NDK、Hvigor、ohpm、hdc、Java 或本工程签名配置。Host 声明文件不能用于编译 HAP。

1. 取功能分支或 PR 的精确 SHA。准备 [华为命令行工具链](https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-command-line-building-app/)，配置其配套 JDK、Node、ohpm、hvigorw、DEVECO_SDK_HOME。工程按 26.0.0，最低 6.1.1(24) 设计。当前无原生库。
2. 在干净的 Git checkout 使用 PowerShell 7。主机测试另用 Node 24。构建脚本先生成忽略的 entry/src/main/ets/Build.ts，写入完整 HEAD。每次切换提交后必须重新运行。用 DevEco 打开前可先执行 `pwsh -File tools/build.ps1 -PrepareOnly`。工程无第三方运行依赖。
3. `pwsh -File tools/build.ps1` 依次运行 ohpm、清理、assembleHap，检查输出内文件的常见私钥及令牌特征，并在 dist/build.log 记录散列。脚本不安装工具、不提交、不签名、不发布。原始本地日志勿公开。扫描属于模式检测，仍须人工核对。
4. 未签名调试包不能直接安装。需要本人合法开发者证书和包含测试手机的调试 profile，bundleName 必须匹配 com.chenyifan.harmonyplay。仅在独立本地副本签名，不要提交 IDE 自动写入的 signingConfigs、证书、私钥及账号配置。对最终签名 HAP 重跑 `pwsh -File tools/scan.ps1 -Hap <路径>` 和 `Get-FileHash <路径> -Algorithm SHA256`，核对来源提交和设备范围，再按授权发布受控 Artifact。本轮没有包、包哈希、安装结果或 Release。

## 实际执行

- 初始化 `7b1168f971cb709d3d5c19f31f4bfe6f0c046c57`，首个应用提交 `3a7b48b0d28ef8b9cbd468d673b5fab30b24a40d`。
- 以下为包含适配层测试的提交的构建预检原文，退出码 2，未启动编译器。

```text
HarmonyPlay 0.1.0 Lab | 4345abf346304875490a45775fca0cbd7ff5e2da
ohpm available=False
hvigorw available=False
hdc available=False
java available=False
node available=True
BUILD_BLOCKED: require HarmonyOS SDK (target 26.0.0), DEVECO_SDK_HOME, ohpm and hvigorw on PATH.
```

主机验证命令如下。45 项通过，0 失败，覆盖共享规则和模拟的系统接口。声明比对通过，详见 [API 矩阵](API_MATRIX.md)。源码模式检查通过，HAP 产物扫描未执行。不可将主机结果计作 G1–G8 通过。

```powershell
node --import ./tests/load.mjs --test tests/host.mjs tests/platform.mjs
pwsh -File tools/scan.ps1
pwsh -File tools/check-declarations.ps1 -Declarations <interface_sdk-js目录> -Tsc <typescript/bin/tsc>
```
