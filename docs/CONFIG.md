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

从可信代码审查记录独立核对以下三项，再在参数页粘贴。信任根是用户确认的提交与摘要，应用不证明审核人身份。

- 提交 `3a7b48b0d28ef8b9cbd468d673b5fab30b24a40d`
- 文件名 `parking`，对应 [原文件](https://github.com/chenyifan030206-png/harmonyplay/blob/3a7b48b0d28ef8b9cbd468d673b5fab30b24a40d/configs/experiments/parking.json)
- SHA-256 `4cb87749cb3ba0913eff450c115592af89172d7373546a33bf5b8c7f09042e99`

主机直连 raw.githubusercontent.com 多次被重置。改用 api.github.com 的 Contents API 并以 raw 媒体类型读取，已在主机核对上述 SHA-256。仅允许指定仓库的 configs/experiments 路径，固定 SHA，禁用重定向，不携带 PAT。按 UTF-8 内容校验（含末行换行），最多 8192 字节，手写校验对应 [Schema](../configs/schema/experiment.json)。只允许四项覆盖。新增协议、认证、权限、代码或动态库需要另审 HAP。样本从默认值改为等待 45 秒，最多重试一次。
