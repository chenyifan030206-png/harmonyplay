# 参数与配置审查

单一运行时定义位于 entry/src/main/ets/config/Config.ts 和 connection/BMW.ts。只开放本地诊断策略。以下阈值是为停车对照实验选择的工程界限，没有宝马或 Apple 规定这些值的证据。低延迟档缩短等待预算，不能推断视频延迟。每次开始时复制、校验并计算配置摘要。修改均须新测试，无须重装。

|类别 / 字段|类型、单位、默认|界限或依据|阶段 / 允许修改|
|---|---|---|---|
|BluetoothConfig invite_ms|整数 ms 30000|10000–90000，MGU 被动等待的本地窗口|RFCOMM，可|
|RecoveryConfig retries|整数次 0|0–2，仅超时或蓝牙服务错误|RFCOMM，可|
|SessionConfig step_ms|整数 ms 10000|3000–20000，普通步骤看门狗|除邀请及同步释放外，可用预设或实验|
|DiagnosticsConfig log_limit|整数条 128|64–512，优先淘汰观察事件|全程，可用预设或实验|
|DiagnosticsConfig 保留|32 MiB / 7 天|本地策略，待发报告单独保护|启动、开始测试和手动清理，固定|
|NetworkConfig|仅验证后绑定，HTTP 连接 8 s、读取 16 s|避免默认路由切换，未获车网句柄|上传和配置，固定|
|DiscoveryConfig|等待本轮邀请|MGU 档案，禁止通用回拨|交接后，未接入，固定|
|VideoConfig / AudioConfig|未协商|不预填编码参数|真实会话后，禁用|
|profile_id|字符串 default|本地预设、custom 或 test_ 加文件名|仅标识来源，随配置变更|

四个档位依次为 default、stable、low_latency、experimental。比较差异后可保存草稿或确认，回滚选择上一个配置再确认。上一个指上次通过校验并应用的值，尚无实车稳定性结论。

## 可重现的下载样本

默认“获取最新已审核实验”先读取 [固定索引](https://github.com/chenyifan030206-png/harmonyplay/blob/0cf956a0f19d01d0e0ccdaf38896300df548d0f0/configs/experiments/index.json)，SHA-256 为 `947de8560b9b2e404c7ec5d66b615c5b2926aed40b2d513ade91ab0a56cbb211`。只选择本版目录中固定并匹配 0.1.1 的条目。此处“最新”限于该信任快照，后续新实验可使用高级模式，不能跟随未审核的分支变化。主机已从 GitHub Contents 回读索引与实验并核对两个散列。手机待验。

高级模式从可信审查记录独立核对以下三项，再在参数页粘贴。信任根是用户确认的提交与摘要，应用不证明审核人身份。

- 提交 `59d83632139109bf1bc512b156a0322f3755662f`
- 文件名 `parking`，对应 [原文件](https://github.com/chenyifan030206-png/harmonyplay/blob/59d83632139109bf1bc512b156a0322f3755662f/configs/experiments/parking.json)
- SHA-256 `1ea6d362d0f6b21b632bcd6dbaf1da9d34b62279a5922aa773767d7b966fbd60`

主机直连 raw.githubusercontent.com 多次被重置。改用 api.github.com 的 Contents API 并以 raw 媒体类型读取，已在主机核对上述 SHA-256。仅允许指定仓库的 configs/experiments 路径，固定 SHA，禁用重定向，不携带 PAT。按 UTF-8 内容校验（含末行换行），最多 8192 字节，手写校验对应 [Schema](../configs/schema/experiment.json)。只允许四项覆盖。新增协议、认证、权限、代码或动态库需要另审 HAP。样本从默认值改为等待 45 秒，最多重试一次。
