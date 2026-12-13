# HarmonyPlay 0.1.1 构建恢复 · LAB_BUILD_READY

2026-12-13 在 Windows 10 Pro x64 19045、PowerShell 7.7 上，从 625e23357ba92118fe61fd3ac53876fdab8f1e24 继续。保留 bundleName com.chenyifan.harmonyplay、目标 26.0.0、最低 6.1.1(24)。最终提交和两份 HAP 的 SHA-256 记录在 [Draft PR #2](https://github.com/chenyifan030206-png/harmonyplay/pull/2) 和本地报告。签名后须重新计算文件摘要。

|验收|状态|依据|
|---|---|---|
|B0|PASS|实际调用 DevEco 配套工具并重新运行 doctor|
|B1 / G1a|PASS|官方模板生成独立 Empty Ability，clean 后重新编译并出包|
|B2 / G1b|PASS|标准和可选 Native 两版 CompileArkTS、assembleHap 成功|
|B3 / G1b|PASS|未签名 HAP 有独立日志与散列，已读回清单和编译提交号|
|B4 / G1c|BLOCKED|有签名工具，缺合法的本地调试签名配置|
|B5 / G1d|BLOCKED|HDC 发现 0 台授权设备，无已签名包|
|B6|NOT_TESTED|手机 T01–T09 未执行|
|B7|NOT_TESTED|手机 T10 未执行，既有合成 Issue #1 仅验证仓库|
|P0|PASS|[依赖图](PROTOCOL_DEPENDENCY_MAP.md)、[认证边界](AUTH_FEASIBILITY.md) 和 [Android 对照](ANDROID_CONTROL.md) 已完成静态审查|
|P1|BLOCKED|NDK 编译、链接、打包与静态 ABI 检查通过，缺手机往返证据|
|P2|NOT_TESTED|无 BMW 实车通信记录|
|P3|BLOCKED|未接入合法认证依赖及完整会话实现|

## 工具来源与版本

首次扫描 PATH、注册表、常见安装目录和 C/D/E/F 可读范围时缺少套件。后续找到用户从华为下载的 devecostudio-windows-26.0.1.450.zip。部署前 D 盘约 684 GiB 空闲。参见[官方版本说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/deveco-studio-new-features-2601)与[下载中心](https://developer.huawei.com/consumer/cn/download/)。套件覆盖 4.0.0(10) 到 26.0.1。本轮实编目标为 26.0.0，未逐版本验证该范围。

- ZIP 的本地 SHA-256 为 07600BF7DDA39F9AFA7DB8FD2E758537295523E76380D3F0C1B28E805CAEA644。
- EXE 的本地 SHA-256 为 3A768EE96A0672266C80DF8DF9770729AD8942FA6C7694456E0FF1918B2913B7。Authenticode 状态 Valid，签署方 Huawei Technologies Co., Ltd.。未独立比对下载页校验值。
- 本地展开签名安装包内的完整套件，按内置 manifest.info 验证 127,712 个文件大小与 SHA-256。未执行系统级安装向导，未改全局环境。IDE 首次启动和账号登录仍需本人操作。

|组件|实测版本|
|---|---|
|DevEco Studio / HarmonyOS SDK|26.0.1.450 / 26.0.1.130 Release，ETS API 26|
|OHPM / Hvigor|26.0.1.220 / 6.26.22|
|构建 Node / 主机测试 Node|24.14.1 / 24.24.0|
|DevEco JBR / HDC|25.0.2 / 3.2.0f|
|CMake / Ninja / Clang / LLD|3.28.2 / 1.13.2 / 15.0.4 / 15.0.4|

## 官方基线与差异

tools/EmptyBaseline.java 调用 Studio 内置 FreeMarker 渲染 New Project、New Module 和 Empty Ability 的实际模板，通过脚本组合项目与 Ability 的资源、清单和页面，省略可选测试依赖和备份。没有手工操作 IDE 向导。基线 HAP 的 SHA-256 为 4FC125BE25889ED93268E83915C0ABBA72C9D7C427662CD9A002E4B728A15A73。

|文件|比对结果|
|---|---|
|根 build-profile.json5|两者均为 default 产品、entry 模块和相同目标。应用采用模板的大小写检查、规范 OHM URL，保留空签名数组|
|entry/build-profile.json5|均为 stageMode 与 default。模板另显式关闭复制代码资源。探针版仅在副本加入 externalNativeOptions|
|两级 hvigorfile.ts|相同 appTasks 和 hapTasks 入口，无自定义构建插件|
|hvigor/hvigor-config.json5、根 oh-package.json5|模板 modelVersion 26.0.1。应用保留 26.0.0 并禁用 daemon，无新增网络依赖|
|entry/oh-package.json5|内部模块采用模板 1.0.0，Hvigor 对首段为 0 的模块版本发出发布警告。AppScope 应用版本保持 0.1.1，versionCode 101|
|AppScope、module.json5、资源|模板分层图标，应用使用 lab.svg。均经 resources/base/profile/main_pages.json 指向 pages/Index。模板 ./ets/entryability/EntryAbility.ets，应用 ./ets/EntryAbility.ets，均与实际大小写一致|

## 每轮结果与修复

|轮次|结果|处理|
|---|---|---|
|预检|缺 ohpm、hvigor、SDK 和配套 Node，退出 2|定位并核验套件，重新发现所有路径|
|基线 1|10310021，es2abc 子进程 spawn cmd.exe ENOENT|使用配套 Node 和 hvigorw.js，规范子进程 PATH 和 comspec 大小写，提供系统命令解释器绝对路径|
|基线 2|Empty Ability 成功|确认可进入应用编译|
|应用 1|00306003，项目路径含不支持字符|每轮独立 git archive，临时短路径展开，不移动原仓库|
|应用 2|10605038，SelfTest.ets T05 头部触发 arkts-no-untyped-obj-literals|显式 Record<string, string>，不关闭检查|
|应用 3|2c986c7 标准与 Native 编译均通过|进一步启用模板严格模式，增加包内校验和负数拒绝探针|
|最终复核|见每次 build.log、package.json 和 report.json|编译日志仍含可能抛异常、createMd 系统能力、未配置签名以及 Native 编译参数未使用等警告。须在手机核验异常路径和摘要支持|

Native 构建实际采用 sdk/default/hms/native/build/cmake/hmos.toolchain.cmake，OpenHarmony 配套 sysroot，目标 aarch64-linux-ohos。通过 SDK llvm-readelf 核查 libhpprobe.so 为 AArch64 ELF64，导出 hp_probe_v1，引用 napi_module_register，依赖 libace_napi.z.so、libc++_shared.so 和 libc.so。标准版不带动态库。T01 仅在探针版调用该桥。下一步在手机验证固定向量、非法输入、恢复和冷启动，再用合成数据测试独立分帧与超时，暂不引入认证材料。

## 复现

使用干净 Git 工作区。将示例变量改成实际套件根目录和全新基线目录，均使用短英文路径。路径仅保存在被忽略的 .private 目录。脚本在进程内设置并恢复 PATH、JAVA_HOME、NODE_HOME 和 DEVECO_SDK_HOME。

```powershell
$ide='D:\DevEco'
$sample='D:\EmptyAbilityLab'
./tools/doctor.ps1 -Root $ide
./tools/build-lab.ps1 -Mode Check -Root $ide
& "$ide\jbr\bin\java.exe" -cp "$ide\plugins\openharmony\lib\freemarker-2.3.34.jar" tools/EmptyBaseline.java $ide $sample
./tools/build-lab.ps1 -Mode Baseline -Root $ide -Baseline $sample
./tools/build.ps1 -PrepareOnly
./tools/build-lab.ps1 -Mode Unsigned -Root $ide
./tools/build-lab.ps1 -Mode Unsigned -Root $ide -NativeProbe
```

各轮执行 ohpm install、hvigor clean、检查旧包、assembleHap，使用 debug 构建模式。dist 下每轮使用独立目录。workspace.txt 指向临时源目录，source.zip 是未注入 Build.ts 的 Git 快照。脚本校验成品 bundle、API、版本、主 Ability、modules.abc 内的完整 SHA 及变体库文件。哈希标识本轮文件，不承诺不同构建时间下逐字节相同。GitHub 托管 CI 运行 host-tests、source-secret-scan、config-schema-tests，arkts-build 显式跳过。未接入私人 Runner。

## 调试签名和安装

1. 在 DevEco 打开标准版已注入 Build.ts 的独立源目录。手机启用开发者调试，USB 连接并授权本电脑。只连接一台受信任手机。
2. 按[官方签名指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V2/signing-0000001587684945-V2/)在 File → Project Structure → Project → Signing Configs 登录本人账号，选择 Automatically generate signature，核对包名与目标设备，应用后选择设备运行 entry。首次启动如提示协议，由本人确认。调试证书、口令和 profile 均留在本机。
3. 如改走命令行，先在被忽略的 .private/debug-signing.json 存放 DevEco 生成的单个 signingConfigs 对象。运行 `./tools/build-lab.ps1 -Mode Debug -Install`，探针版再加 -NativeProbe。脚本用官方工具 verify-app 验签并重新计算 SHA-256。独立安装可用 `./tools/install-lab.ps1 -Report <本地调试构建的report.json>`。
4. 用 `./tools/collect-device-info.ps1` 查询脱敏状态。确认 [HDC](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/hdc/) 安装及启动回执，再目视核对前台页面，执行[离车自检](PHONE_SELF_TEST.md)。T10 单独授权。只在本地保留调试包、证书、真实日志及设备信息。
