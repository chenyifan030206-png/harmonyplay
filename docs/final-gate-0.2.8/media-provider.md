# P3 · 本机音频、驻车媒体与车端接入核验

**原生接入判定：`NATIVE_CARPLAY_PROVIDER_UNAVAILABLE`。** 本工程没有获得可将普通 HarmonyOS 手机作为 CarPlay 发送端的受支持接口。手机支持 HiCar 不等于这辆车提供 HiCar 接收端。本轮原生只实现手机本地播放，不进行协议移植、不改动配对或认证，不依赖额外系统权限。不据此预判 Android 既有会话结果。

## 1. 手机端与车机端的边界（2026-12-16，公开文档一次核验）

| 接入角色 | 公开入口、授权和可获得性 | 适用于本项目吗 |
|---|---|---|
| iPhone 应用，车内模板 | [Apple CarPlay](https://developer.apple.com/carplay/)、[场景代理](https://developer.apple.com/documentation/carplay/cptemplateapplicationscenedelegate/) 及[应用授权](https://developer.apple.com/documentation/carplay/)。iOS SDK 中可查，应用按类别申请 entitlement。普通场景的 Swift 回调是 `templateApplicationScene(_:didConnect:)`，参数为 `CPTemplateApplicationScene, CPInterfaceController`；导航应用另有 `templateApplicationScene(_:didConnect:to:)`，增加 `CPWindow`。 | 由 iOS 在已有 CarPlay 环境派发，不是向车机拨号的 API，不能从 ArkTS 调用。 |
| 车辆系统集成 CarPlay | [Apple 车辆系统入口](https://developer.apple.com/carplay/)指向 [MFi](https://mfi.apple.com/)。车企/系统厂商的合作接入与普通车载应用开发是两类权限。 | 未取得该类 SDK 或合作资格；无可核验的第三方 HarmonyOS 手机发送接口签名。 |
| 华为手机应用 | [Car Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-Guides/car-introduction/) 的 [smartMobilityCommon](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/car-smartmobilitycommon/) 提供 `getSmartMobilityAwareness().getSmartMobilityStatus(type: SmartMobilityType): SmartMobilityInfo`，类型可取 `SmartMobilityType.HICAR`。公开声明可查，涉及 `ohos.permission.ACCESS_CAR_DISTRIBUTED_ENGINE`、对应系统能力和适配条件；本包未申请该权限。 | 查询现有服务，不发起 CarPlay，也不把不支持的车辆转换成 HiCar 认证车机。未在本机验证 SDK / 授权。 |
| 华为车机硬件厂商 | [HiCar SDK 角色](https://developer.huawei.com/consumer/cn/doc/DP-HiCar-Guides/huawei-hicar/)；[HiCarAdapter](https://developer.huawei.com/consumer/cn/doc/HiCar-References/is-support-hicar-0000001592411569/) 的 `boolean isSupportHiCar(String bluetoothmac)` 是[厂商 HMI 侧](https://developer.huawei.com/consumer/cn/doc/HiCar-Guides/check-hicar-support-0000001541760816/)检查手机的接口。 | 需由车机厂商集成、适配和认证。本工程没有厂商 SDK，不调用该接口，不采集蓝牙地址。 |
| 本车核验 | [华为手机表](https://consumer.huawei.com/cn/phones/hicar/available-phone/)含 Pura X Max；[HiCar 车型表](https://consumer.huawei.com/cn/phones/hicar/available-car/)宝马栏本次仅见 **2027 新世代 iX3**。另见 [BMW 中国长轴版 iX3 资料 p.2](https://www.press.bmwgroup.com/global/article/attachment/T0455143EN/642832#page=2)。[Apple 中国车型表](https://www.apple.com.cn/ios/carplay/available-models/)按 BMW 车型、年份列举 CarPlay 支持。 | IDC23 是日志中的车机标识，不能反推具体车型、年份、地区配置或 HiCar 支持；以实车菜单、车型和厂商说明为准。支持列表本身不提供开发 SDK 或发送接口。 |

工程内未提供可用的正式原生导航服务配置。本轮不新增位置权限、地图、假转向提示或录屏，不修改车机。若车辆确实支持 HiCar，可通过车机原厂入口使用已适配应用；若只有 CarPlay，使用受支持的 iPhone 是另一条原厂路径。

## 2. 原生：用户主动选择的本机单曲

在 `diagnostics/harmonyos/entry/src/main/ets/` 下，`pages/LocalMediaPanel.ets` 和 `probe/LocalMedia.ets` 复用原界面的组件样式和 EntryAbility 前后台钩子。原有 NativeProbes、AudioCheck 短提示音、Codec 能力声明和 Canvas 仍独立；前述任一项都不能产生单曲播放或接收端确认。本轮未新增可选原生编码链，未测原生 H.264 输出。

1. 离车真机先在上方确认真机模式，默认 HOST 不作为手机证据。打开「本机单曲」→「选择音频」，选一首有权播放、未加密的本机音频。调低系统媒体音量后点「播放」，再试「暂停」「继续」「停止」。切后台停止，返回不自动续播。
2. [系统选择器](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/select-user-file/) `new picker.AudioViewPicker(ctx).select(options)` 限一首；取消或不支持的返回不打开文件。只在用户另点播放后按[文件 URI 授权](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/user-file-uri-intro/)用 `fileIo.open(uri, fileIo.OpenMode.READ_ONLY)` 获取描述符。无媒体库遍历、额外存储权限、网络 URL、持久化授权或文件名导出。
3. [AVPlayer](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/using-avplayer-for-playback/) 绑定 fdSrc，按 initialized → prepare → prepared → play。只有当前前台播放器进入 playing 且随后收到正的 timeUpdate，才记录一次 `NATIVE_LOCAL_PLAYBACK / PASS / PLAYBACK_PROGRESS`。这是播放进度证据，是否听见仍需本人判断。受保护内容通知、权限拒绝、失败、超时与取消均不生成成功。停播前作废回调，先释放播放器，再关文件；迟到资源单独释放。
4. schema 3 通过 `GateLog.ets` 的 `recordMedia(result, code, run)` 记录本次选曲会话，来源为 HOST 或 BENCH_PHONE；不写入原始异常、位置、文件、通知或车端信息。无正式接入归因 `NO_AUTHORIZED_PROVIDER`，不是某次车端会话失败。

## 3. Android：PR #8 实际源码，非离车本机播放器

核对位置为 [#8 补丁](https://github.com/chenyifan030206-png/harmonyplay/tree/d43acb4cef35cd198e71063018c4d693027e6872/integrations/hypercar-drive-0.2.7) 还原至 HyperCar .699 后的 `app/src/main/java/io/github/hypercar/`，行号按 P0 基线，P1 插桩可使行号偏移。

- `session/HyperCarRepo.kt:7385,7484–7504`、`session/ParkedPolicy.kt:15–18` 核对选定车机、现有会话、attempt 和 owner。离车打开「驻车卡片」时可查看入口，拒绝可选通知权限不应阻塞其他操作；没有获准会话时选曲、停曲不可用是预期结果。失败后应仍能查看报告、操作主页。没有另做离车伪会话。
- `session/ParkedCaster.kt:70–116,160–191` 创建应用专属私有显示和 Presentation，绘制卡片；`spike/SpikeCaster.kt:221–256,367–368` 用 MediaCodec 输入表面和实际编码输出计数。等待编码帧后才公开当前 owner。`session/HyperCarRepo.kt:7247–7256` 另查管线音频状态及已写入视频帧数。
- 驻车 P 挡，正常会话成立、画面获本人确认后，在「选择一首音乐并发送到本车」选一首再点「停止音乐」。`ui/screens/HomeScreen.kt:428–455` 只接受 OpenDocument 返回、对应当前 owner 的文件。`session/ParkedAudio.kt:17–90` 通过 MediaExtractor 选音轨并拒绝加密样本，MediaCodec 解码到单/双声道 16 位 PCM；`ParkedCaster.kt:117–145` 和 `HyperCarRepo.kt:230–236` 复核仍属当前会话再提交，停止或改选取消旧任务。PCM 提交不是听见。
- 可选通知使用权仅用于同一 Android 环境内真实高德或 Google 地图导航提示。`session/ParkedCaster.kt:52–61` 与 `ParkedGuidance.kt:17–50` 过滤来源、持续导航类别和有效期，15 秒后不再沿用；无有效提示就保持等待，不提供整幅地图。不可在驾驶中操作。

## 4. 七项证据互相独立

| 原生本机 | Android 发送端 | 车端本人逐项确认 |
|---|---|---|
| NATIVE_LOCAL_PLAYBACK：AVPlayer 实际进度 | ANDROID_LOCAL_DRAW：应用卡片绘制 | RECEIVER_DISPLAY_CONFIRMED：车屏实际呈现本次卡片 |
| 不推导车端声音 | FRAME_ENCODED：编码输出 | RECEIVER_AUDIO_CONFIRMED：指定单曲随本次操作启停 |
| 不提供原生导航 | FRAME_WRITTEN：本次流帧已写入 | NAV_CUE_CONFIRMED：车屏实际出现对应的真实导航提示 |

只按发生的事件记账；表格横向不代表因果或自动通过。蓝牙音乐、PCM 提交、信号包和手机端提示均不代替车端确认。未进行的操作记 NOT_RUN，无法判定的结果记 UNKNOWN。

**云端复核范围。** `cd diagnostics/harmonyos && node --test tests/media.test.mjs`（Node 24.24.0）通过：用本机替身覆盖播放回执、前后台切换、迟到文件、权限拒绝、受保护音频通知、取消和超时，不触发真机服务。另将 LocalMedia.ets 与 B 的 GateLog.ets 临时复制为 .ts，用 TypeScript 5.8.3 strict/noEmit/skipLibCheck 对照 [OpenHarmony 公开接口 8a86234](https://github.com/openharmony/interface_sdk-js/tree/8a86234f0d542e5062e24e948652f5a484d90904) 的 api、kits 声明检查通过（数值别名按 number、canIUse 按布尔查询）。这是 API 类型交叉检查，不是华为 SDK 26.0.1.130、ArkUI 编译、签名或安装验证。P3 环境无可用 adb、emulator、hdc 或实车，未运行两端实机、模拟器、真实扬声器与车载界面。实际集成构建及签名状态以 P4 BUILD.md 为准。
