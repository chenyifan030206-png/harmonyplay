# 连测匣 0.2.6 (206) · 驻车切网与离车测试台

**当前是独立 Stage 工程源码，不是安装包。构建状态 BUILD_BLOCKED。没有 CarPlay 会话、车机渲染或投屏成功结论。** 版本基于 PR #5 的 0.2.1 诊断源码，沿用连测匣的包名、名称和既有分层图标。启动图使用对应单层前景，非分层描述，待在 DevEco 预览确认；未替换任何已发测版本。原工程和原有上传模块不动。Android/卓易通的独立实际控制路由修复在 [GPL 上游补丁](../../integrations/hypercar-scoped-route/)；它不能打进本 HAP。此版把单网络租约、同接口路由判门和有界等待接入原生 **自有测试端**。本工具不启动 Shizuku，不要求开 Android 无线调试。

## 先从实际现象选入口

**已有 HyperCar 的“连接 Wi-Fi”日志时，优先用它。** 不要公开整个日志。将一次尝试对应的 UTF-8 纯文本存到自己的电脑，进入本目录执行：

```sh
python tools/hypercar_local.py "本次尝试.txt"
```

仅打印识别出的有限事件名，无路径、时间、地址、设备名、密钥或原行。识别正常或按导出时间戳串接的记录，给出最后可证阶段、下一个需要的证据及故障类别。缺证不当失败；若结果提示 SELECT_ONE_ATTEMPT_WITHOUT_HISTORY，请从单次 PREFLIGHT 或对应握手开始截取，不要把启动时嵌回来的“上次运行”日志混在一起。没有记录时返回空数组，不代表某步骤没有执行。最多保留最后 120 项，过长单行会跳过。工具不混合分析多次尝试，也不推断原因；请自行先按单次重试截取。阶段解释见[源码核对和判读](WIFI_HANDOFF.md)。

**驻车观察，仅在安装 204 后使用。** 停稳并挂 P 挡；点顶部“已驻车，观察 60 秒”，保持连测匣在前台。在车机上使用正常的添加设备入口，手机如有系统 Wi-Fi 提示，按实际情况作选择。没有提示就选“没有看到提示”。只在手机前台每约 1 秒取样；若进入设置或切换应用，测试终止，回来后可另起一次。现在会分别记录 Wi-Fi 有无链路本地 IPv6 源地址、同接口直连路由、其他 IPv6 源地址，以及同一网络由缺项转为候选可用或反向退化的时机。IPv4 绑定成功不代表 IPv6 可用，候选可用也不代表对端可达。可提前结束，按实际环境选“真机 · 查看切网记录”或模拟器入口。关注 `linkprobe.handoff.1`，与旧版“脱敏摘要”和“驻车记录”分开。不要仅靠这组观察推断其他 App 专属 Wi-Fi 或车机网络的状态。

**可选：离车，在自有受信局域网验证单个 Wi-Fi 套接字的端到端通信。** 不要把车机、路由器或陌生设备当作测试端，禁止公共网络。由自己的电脑和手机接入同一个普通 Wi-Fi；电脑安装 Python 3.9 或更高版本，查看 Wi-Fi 接口 IPv4 与掩码，例如 255.255.255.0 对应 /24。进入本目录执行下列命令，把示例替换成电脑实际接口，不要用通配地址：

```sh
python tools/bench_peer.py 192.168.50.11/24
```

电脑显示地址及一次性八位标记。手机点“可选：离车测试台”，输入这两项并点“仅连接我的测试端一次”。这不是蓝牙配对码。工具仅接收一次，等待 90 秒，失败请重启工具；不放宽系统防火墙、不关闭安全软件。只等待当前 Wi-Fi 句柄和接口；缺直连路由先限时等待，不走默认网络、网关或陌生服务。换网终止；图像回执前再复核。测试端返回标记，手机核对一致才发送一帧 32×12 的预设 RGB 彩条；电脑逐字节匹配后发回回执。电脑端 `BENCH_FRAME_VERIFIED`、手机端 `BENCH_ACK_MATCH` 表示自定义测试协议双向通信，不是 H.264、AirPlay、CarPlay 或车机显示测试。短码仅用于防误发，不是加密认证，勿在不可信网络使用。

## 构建和发测

1. 在已安装 DevEco 26.0.1、对应 HarmonyOS SDK 的专用环境中打开本目录。基本版不依赖 Native SDK，不声明 AVC 支持。有 NDK 时建议先运行 `node tools/codec-variant.mjs`，打开生成的 `dist/native-codec` 工程；该版通过硬件能力描述查询 AVC 及 720p30 支持，不报告实际硬编完成。两者同一包名/版本，不并行上传。生成器不会复制原签名或覆盖已有输出。
2. 在选定工程内通过 DevEco 运行所需的签名配置；不得将任何账号、凭据、证书、密钥、设备标识、手机原始日志写入仓库。可先尝试无签名编译，生成的未签名包不能直接安装。

```sh
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
```

3. 提交前核对实际包名、版本、双层图标、独立展示图和测试描述。**隐私声明须更新**：旧版仅本机诊断的描述不能沿用。新版会在用户手动启用离车模式时，向用户指定的自有电脑单次发送合成彩条；对端能看到连接源地址。应用不持久化测试地址、标记或任何原内容，不采集相册或屏幕。旧版可选麦克风与蓝牙权限仍按需授权。驻车观察不发包、不扫描、不尝试连接车辆。正式 CarPlay 会话、主动连接及跨应用投屏需要有经确认的鸿蒙公开或正式授权入口。本项目没有把 Android 专用权限、凭据或协议栈带入 HAP。先核对测试隐私文本、用户授权和发布政策，再走本人邀请的包自检、结果复核与 AppTest 流程。上传、自检、邀请送审、通过、安装和车端成像都要分别核实。

## 主机验证

```sh
node --experimental-transform-types --test tests/*.mjs
python -B -m unittest discover -s tests -p "test_*.py" -v
```

- 云端 Linux、Node 24、Python 3：43 项 Node 与 11 项 Python 测试通过。包括对实际页面回调做主机替身调用、校验按钮绑定、管控状态转换、错码、截断和分片、换网失效、超时及前后台取消。包含“Wi-Fi 已绑定但仅见 IPv4、只有链路本地 IPv6 目标”及“IPv6 后续在同一 Wi-Fi 就绪”两类合成回归。真实回环 TCP 中 TypeScript 生成的彩条由 Python 逐字节验证；网络接口和系统套接字 API 在该测试中由替身接到回环，不是手机网络。
- 对非 UI 探针使用 [OpenHarmony 动态声明](https://github.com/openharmony/interface_sdk-js/tree/8a86234f0d542e5062e24e948652f5a484d90904/api) 与临时类型别名作 TypeScript 5.9.3 严格检查，通过。生成了可选原生版的独立源码。均不等于 ArkUI 编译、视觉预览、真机或实车验证。
- 官方 devecocli 1.3.1-stable 运行 `devecocli build --build-mode release` 受阻：Linux 缺官方 Command Line Tools，未配置 `DEVECO_CLI_CLT_PATH`，未找到 ohpm 或 hvigorw。未签名、未上传，不将旧工程编译证据归到本版。

**English quick start.** Park first. Start the 60-second foreground observation, operate the vehicle's normal add-device screen and choose the Wi-Fi prompt actually seen. Review the handoff log. For an isolated transport check only, run `tools/bench_peer.py` with your own laptop's private Wi-Fi IPv4/prefix on a trusted home LAN. Enter the laptop address and one-time marker in the separate off-car panel. The response validates one synthetic image, not a projection session. Use `tools/hypercar_local.py` on one attempt's text log; share only its redacted labels.
