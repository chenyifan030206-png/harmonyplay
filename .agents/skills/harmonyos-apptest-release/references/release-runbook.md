# AppTest 邀请测试发布手册

## 已验证的链路与基线

- 这条路径面向原生鸿蒙手机，无须 USB、HDC 或首次安装 Shizuku：DevEco Release → 就现有包名签名并仅测试上传 → 华为 AppTest 邀请审核 → 受邀账号在手机 AppTest 安装。
- 2026-12-15，项目所有者报告 AppTest 已通过，与此前送审的 0.2.2（202 / 构建 1）记录相符；未在此归档中独立回读通过页面，也没有把该报告当作实际手机安装成功。已知 0.2.2 曾以连测匣（LinkProbe）名称完成云签名、仅测试上传，并提交仅含本人账号的邀请测试。
- 0.2.3（203 / 构建 1）修的是包内图标：应用和 EntryAbility 引用分层资源，1024×1024 透明前景与全不透明背景分别打包。Windows 实编成功，20 项主机测试通过；上传后合法性达标并启动独立上架自检。其云检结论与 AppTest 审核未随本次归档确认。0.2.1 上架自检中的图标 UX 警告，和邀请测试中含 Harmony 名称的商标问题是两个独立反馈。
- 本仓库当前可追溯原生基线：[PR #5 的 3221494](https://github.com/chenyifan030206-png/harmonyplay/tree/3221494a63b55245c87255b9f7a945ee87d93b33/diagnostics/harmonyos)。0.2.2 / 0.2.3 归档时未核实签名包对应的源码已回填 GitHub。下一轮先导入经授权的无密钥源码到专用分支，核对品牌、权限、分层图标及版本，再做功能差异；若无法取得源文件，标明是从 0.2.1 基线重建，不能冒充原版本。

## 1. 构建与包检

- 已用 DevEco Studio 26.0.1.450；原生基线记录 HarmonyOS SDK 26.0.1.130。新环境先核对所需 SDK、Java/JBR、Node、ohpm 和 Hvigor；Windows 若 Java 找不到，把所用 DevEco 安装的 `jbr/bin` 放进本次构建进程 PATH。Linux 可先执行 `bash tools/cloud-build.sh doctor`；仓库 `build` 入口只构建 Debug HAP，不产生 AppTest Release 包。
- 在 `diagnostics/harmonyos` 执行 `npm test`（Node 24；基线实际调用 `node --experimental-transform-types --test tests/*.mjs`）。核对权限及中文说明，尤其麦克风用途、日志处理与网络行为；如实声明数据收集，不套用未发生的服务器传输。
- 用 DevEco Release 对应的 `assembleApp` 产出 .app，通常在工程 `build/outputs/default/`；记录实际工具链、输出路径和构建退出码。检查内部 HAP 的包名、版本、设备类型、应用名和图标资源。没有发布签名的 HAP/.app 不能当作可直接安装包。
- 图标预检：入口图标与应用图标引用真实分层资源；前景/背景分别为 1024×1024，背景 Alpha 全不透明、边缘未预绘圆角。核对两层和描述文件确实进包。商店展示图单独检查。记录文件哈希；分别标识未签名包与可验证的签名产物，不能共用哈希。

## 2. 签名、上传和云检

1. DevEco 打开正确工程，调用“上传产品”或分发功能。选择本轮 Release .app，对照现有应用及包名，选 **AppGallery Connect（仅测试）**。已验证的这轮使用有权限账号及匹配的华为云签名。若需要重新登录或签名授权，等待本人处理；不要在 GitHub 放证书、签名配置秘密或 AppGallery Connect 密钥。
2. 在开发者中心 **应用上架 → 软件包管理** 回读精确版本、构建、手机类型和“仅测试”。核对合法性报告；候选不可选时先查这列、实际构建、渠道、设备类型和应用身份，不反复上传。
3. 对精确构建启动 **上架自检**（已经检测中不重复发起）。报告出来后读通过状态及详细项，尤其 UX 中的图标。即便总状态“通过”，也要核对警告是否清除。按报告定位实际问题，更新版本后再测。华为自检结束邮件是完成通知，图标结论以详情为准。

## 3. 邀请审核与手机安装

1. 在**邀请测试**创建或继续正确版本的草稿；不要误在“应用上架 → 版本信息”处理公开发布。绑定已上传的精确构建，填写测试目的、可用功能、手机类型及测试期；诊断版只能描述已经实现的能力，不声称 CarPlay 投屏。
2. 核对当前隐私条款及实际数据行为；沿用已经确认的本人测试对象，成员仍须核对。不要因为想加快审核就改变群组类型或扩大用户范围，不开启公开邀请链接。选择平台的测试通知。
3. 在授权后提交一次，回读构建和状态。预审/等待审核不重复提交；退回则先读取原文并定位是否代码、素材或资料问题，再修正，不能用改名掩盖真实功能。
4. 通过且开始时间已到，华为会按其邀请流程通知预录入的测试账号。手机用相同华为账号登录 AppTest；首次按官方通知兑换，后续可在 AppTest 查看可测版本。通过与可见、已兑换、已安装和已启动分别记录；二维码或邀请码不进 GitHub。

## 4. 诊断回归、证据和自动化

- 验收分四层：主机/构建；华为合法性与云检；AppTest 审核及手机验证；真实车机。只有实际执行并有证据的格子标 PASS。
- 手机：核对版本后启动，读取蓝牙、Wi-Fi 与本机回环，试彩条触摸、短提示音、可选麦克风与后台恢复。车辆场景仅驻车，记录前/中/后三次采样；没有实际协议会话、首帧或声音回执，不报对应成功。原生诊断不需要 Shizuku；HDC 与 Android ADB 不互换。
- 发布记录只包含经过核对的构建身份、测试结果和脱敏证据。不得提交签名私钥、令牌、联系方式、邀请码、设备/MAC 标识或原始音频；公开仓库也不上传签名包、未脱敏报告或私人构建日志。
- 手工路径已走通；云端可先处理源码、自动测试、构建与预检。华为有邀请测试 API，但只有确认本项目获授权、最小权限与签名/上传渠道可用，并完成单构建验收后，才能说全部无人值守。API 的邀请检测报告能力不能自动推断覆盖独立软件包自检。未配置时报告 `AGC_AUTH_REQUIRED`，不重启已暂停的 Computer Use 或轮询。
- 重试前先按 **包名 + versionCode + 构建号** 回读华为；同构建已上传、送审或已通过时继续下一步，不重复创建。云检合规项未清、无签名或账号权限不明时停下，不公发、不撤单。

### 官方参考
- [华为 AppTest 邀请测试](https://developer.huawei.com/consumer/cn/doc/App/agc-help-apptest-invite-test-guide-0000002258174270/) · [创建及发布测试版本](https://developer.huawei.com/consumer/cn/doc/app/agc-help-apptest-release-testapp-0000002292711385/) · [测试对象和兑换](https://developer.huawei.com/consumer/cn/doc/App/agc-help-apptest-invite-testuser-0000002258071224/)
- [软件包管理、合法性、云自检](https://developer.huawei.com/consumer/cn/doc/app/agc-help-release-app-upload-pkg-0000002277983368/) · [分层图标](https://developer.huawei.com/consumer/en/doc/HarmonyOS-Guides/layered-image/) · [邀请测试 API](https://developer.huawei.com/consumer/cn/doc/App/agc-help-test-api-guide-0000002236015562/)
