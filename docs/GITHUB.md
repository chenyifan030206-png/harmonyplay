# 公开诊断与上传

0.1.1 支持 SELF_TEST、BUILD_CAPABILITY 和 BMW_FIELD。上传页能预览将提交的完整标题和正文。授权前后若报告摘要变化，须重新预览。自检每次提交单独确认，其他测试的持续范围授权可在 GitHub 页撤销。如果保存撤销失败，本次进程立即停用，界面提示检查存储并重试，重启前应确认已保存。撤销不删除历史 Issue，不撤销 GitHub 令牌。无自动上传。

仓库 [chenyifan030206-png/harmonyplay](https://github.com/chenyifan030206-png/harmonyplay) 公开可读。应用不需要 GitHub 才能启动探测。**上传后内容公开，请先核对范围。**

1. 在 [GitHub 个人令牌设置](https://github.com/settings/personal-access-tokens) 以具备本仓库权限的账号创建短期 Fine-grained PAT。仅选择目标仓库，授予 Issues 读写和基础 Metadata 只读。无须 Contents 写、Workflow 或管理权限。如果账号无法限定目标仓库，请使用离线导出。不要发送令牌给开发者。
2. 在 GitHub 页输入后安全保存，解锁状态下使用系统 Asset Store，不回显或写入普通文件。读取检查只能验证该请求可读，不能证明写权限、有效期或授权范围。首次测试上传会真实创建公开 Issue。撤销时清除本机凭据并在 GitHub 设置中撤销。
3. 在诊断页选择标签，再上传。首次确认范围，后续每次点击授权该次提交。应用按固定字段重建报告，再做敏感模式检测，不接受任意日志对象。只包含随机会话、车机档案、系统大版本/API、设备类别、构建、配置、时间、错误码、阶段、指标和预设标签。自由输入、真实设备标识、SSID、凭据、堆栈、抓包及媒体不进入报告。时间和配置仍可能关联到测试人员。谨慎授权。
4. 首次提交冻结反馈和参数，生成摘要。完整导出为单个 JSON，events 是结构化数组。在线正文最多 40 KiB，优先失败、转换，最后观察事件，omitted_events 包含环形缓冲及在线裁剪。SHA-256 对 Markdown JSON 代码块内部的紧凑 UTF-8 文本计算，不含末尾换行。无 ZIP 附件。
5. 使用 [GitHub Issues REST API](https://docs.github.com/en/rest/issues/issues#create-an-issue)，POST 前落盘 UNKNOWN，收到 201 先标 CREATED。核对预期仓库 URL、Issue ID、编号、标题、会话和完整正文后，另发 GET 按编号回读，确认一致才记 CONFIRMED。请求前失败为 NOT_SENT，已知拒绝为 REJECTED。201 响应损坏或读取失败只允许查询，不盲目重发。GitHub 页可打开链接。每个 Session 一份 Issue，复测产生新 ID。

## 失败时

本地持久化，POST 前先写未确认标记，无后台上传。无网或凭据失败先检查资产库和网络。401 检查过期，403 / 429 检查权限和限流，404 检查访问范围与 Issues 功能，422 需核对校验错误。5xx、超时或中途退出需排查已创建记录。按 5、10、20、40 秒等退避，限流遵守可用响应头，至少等一分钟。重试必须再次点击。

未确认的写请求先检查最近至多 500 条含关闭状态的记录。已找到同会话同摘要则保存链接，冲突或检查范围不完整时停止。最多五轮提交尝试，超限可导出，必要时人工查重。并发跨设备提交、第三方编辑或服务端延迟不能保证严格一次。不可通过反复新建会话重发同一次报告。

[合成样本 #1](https://github.com/chenyifan030206-png/harmonyplay/issues/1) 用 tests/synthetic.mjs 构造后通过 GitHub 连接器提交和回读。它验证公开仓库可写和结构可读。手机端 TLS、PAT、实际上传队列均待验。
