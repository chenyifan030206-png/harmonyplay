# 0.1.1 构建恢复 · BUILD_BLOCKED

## 2026-12-13 实测

从 625e23357ba92118fe61fd3ac53876fdab8f1e24 继续开发。Windows 10 Pro x64 19045，PowerShell 7.7.0。扫描注册表、PATH、下载目录和 C/D/E/F 文件系统（可读范围，包括隐藏目录和缓存）。使用 discover-sdk -FullScan 再查一轮。F 盘约 3.6 GiB 空闲，C 约 344 GiB，D 约 684 GiB，E 约 1055 GiB。套件和基线建议放 D 盘短路径。

|项目|实测|官方 26.0.0.865 配套|
|---|---|---|
|DevEco Studio|未找到 IDE、安装包或配套 CLI|Windows x64 26.0.0.865 Release Patch|
|SDK / NDK|未找到商业 SDK，实际支持范围未知|HarmonyOS 26.0.0 Release，目标范围 4.0.0(10)–26.0.0|
|OHPM / Hvigor|均不可用|26.0.0.630 / 6.26.9|
|Node|主机 v24.24.0，构建专用未找到|24.14.1，优先工具自带|
|Java|找到并运行 Microsoft OpenJDK 21.0.13.1，尚未与该 SDK 联编|优先使用 DevEco JBR|
|HDC / 签名工具|均未找到，不能断言手机数量|待套件安装后检测|

来源为[版本配套](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/overview-2600/)与[工具版本表](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/deveco-studio-new-features-2600/)。从[产品页](https://developer.harmonyos.com/cn/develop/deveco-studio)到[官方下载中心](https://developer.huawei.com/consumer/cn/download/)需要账号登录及协议确认。未获得官方 Windows 包及校验值，未安装未知来源工具。未使用 26.0.1，须先核对厂商对 26.0.0 目标的支持。无需把开发者凭据交给其他人。

## 解决顺序

1. 使用本人华为账号进入下载中心，选择 Windows x64 DevEco Studio 26.0.0.865，按需确认协议。优先完整 IDE，便于创建官方基线和自动签名。若仅有同版 Command Line Tools，可先验证编译工具。核对页面公布的校验算法与文件哈希，例如 SHA-256 使用 Get-FileHash。只有校验匹配才安装。
2. 在 IDE 创建全新的独立 Empty Ability 手机工程，保留目标 26.0.0、最低 6.1.1(24)。勿将其覆盖到 HarmonyPlay。用下列 Baseline 命令执行 ohpm install、clean、assembleHap，检查日志中的 ArkTS 阶段和新的未签名输出。未过 B1 时先修复基线，不把手写工程当作官方样例。
3. 比对根和 entry 的 build-profile.json5、hvigorfile.ts、oh-package.json5，hvigor/hvigor-config.json5，AppScope 图标与 label，module.json5 的 Ability / pages 及资源路径。目前没有官方模板，差异待查。然后再做 Unsigned。每个应用构建从 git archive 取干净提交，自动写入 Build.ts，每次使用独立 dist 子目录。原始日志和调试信息不入库。
4. B3 后优先按[官方签名指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V2/signing-0000001587684945-V2/)在本地隔离工程登录和使用自动调试签名，确认 bundleName 和授权手机。若用 Debug 脚本，需先在 .private/debug-signing.json 本地放置 DevEco 生成的单个 signingConfigs 对象（不是整个数组），凭据引用仅用本地路径。脚本在隔离目录临时应用，结束时恢复无签名构建描述。不得将密钥或该目录传到仓库。调试产物只保留在本地。
5. 手机启用开发者调试并确认 USB 授权。[HDC](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/hdc/) 只允许一个授权目标，报告中不显示设备 ID。安装脚本核对本地报告标记、当前 Git HEAD、文件哈希及安装与启动命令返回。还需目视核对前台页面。命令回执不证明 UI 可用。

### PowerShell 7

```powershell
./tools/doctor.ps1 -Root 'D:\DevEco Studio'
./tools/discover-sdk.ps1 -FullScan
./tools/build-lab.ps1 -Mode Check
./tools/build.ps1 -PrepareOnly
./tools/build-lab.ps1 -Mode Baseline -Baseline 'D:\HPBaseline'
./tools/build-lab.ps1 -Mode Unsigned
./tools/build-lab.ps1 -Mode Debug
./tools/collect-device-info.ps1
./tools/install-lab.ps1 -Report '<本地调试构建的 report.json 路径>'
```

Debug 可加 -Install。P1 单独加 -NativeProbe，要求配套 NDK。默认构建不引入原生依赖。工具自动发现优先安装根和已缓存目录。路径在被忽略的 .private/toolchain.json 和 doctor.json。若使用 CLI 且不自带 Node，仅通过当前进程 HP_BUILD_NODE 指定经厂商核对的 node.exe。构建时设置 PATH、JAVA_HOME、DEVECO_SDK_HOME，结束恢复。未全局替换 Node。

## 日志及证据

|轮次|结果|处理|
|---|---|---|
|0.1.0|仅按 PATH 检查，未发现 Java|本轮定位独立 JDK 21，构建 Node 和主机 Node 分离|
|0.1.1 官方模板预检|退出 2，未执行 OHPM 和 Hvigor|等待官方套件和 Empty Ability 目录|
|0.1.1 应用预检 c43100cfba3e7bace6154c79e8a44010a28a701b|退出 2|未进入 ArkTS，真实编译错误列表不可得|
|P1|隔离工程注入检查通过，Windows C++ 核心对象编译通过|未编译 Node-API 桥和鸿蒙共享库，未验证运行时|

本地预检原文如下。不存在商业编译日志、HAP 或 HAP 散列。

```text
0.1.1 | Unsigned | c43100cfba3e7bace6154c79e8a44010a28a701b
BUILD_BLOCKED: missing ohpm, hvigor, sdk, node; compiler not started
```

GitHub Actions 使用只读权限、GitHub 托管 Linux 执行 host-tests、source-secret-scan、config-schema-tests。[首轮 PR 运行](https://github.com/chenyifan030206-png/harmonyplay/actions/runs/49088463948) 已完成。arkts-build 明确跳过。没有配置自托管 Runner、发布或自动合并。
