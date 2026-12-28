# 交付回执 · 0.3.5（305）

**BLOCKED_SIGNING · IMPLEMENTED_NOT_DEVICE_VERIFIED**。工程已编译、链接和打包。当前没有可直接安装的签名包，未确认车端投送结果。14 项主机单元测试通过，未执行设备、模拟器或实车测试，未上传 AppTest，未合并或发行。

[唯一未签名 Release APP](artifacts/HarmonyPlay-305-BLOCKED-unsigned.app) · 2,220,925 字节

| 对象 | SHA-256 |
|---|---|
| APP | `8e5e7e6a0931a36865883fb2278446c659ced6a83d6ba202f513fdb290473e0e` |
| 内含 entry-default.hap | `fcbce8b5150e6e3e88f9ced0b754008c11ac3aab6016c69541705013abee311c` |

对应 Git 提交为最后一次更新此 APP 的提交，可运行 `git log -1 --format=%H -- docs/native-starpivot/artifacts/HarmonyPlay-305-BLOCKED-unsigned.app`。完整 SHA 同时记录在 Draft PR。源码由暂存索引导出到独立短路径，构建后逐文件比对，只有 OHPM 重写的锁文件有 CRLF 与 LF 差异。

## 305 · 等待授权上传

已移除手输配对码，保留完整认证。依据新日志的 6 次首读 2901054 修正连接生命周期，增加 IDC23 限定出站与首包前有限重接。见[认证核对](AUTH_AUDIT.md#305-首读与自动注册)和[内部测试](BUILD.md#305-内部测试)。本次 HAP 为 6,520,305 字节。已核对 BUILD_305、首读断链和出站事件、原生链接、五份许可，旧配对码状态已从 ABC 移除。等待上传，不代表车机已连接或已通过云签。

## 304 · IDC23 启动顺序和并发处理

见 [303 调用链推演与 304 修复](IDC23_303_AUDIT_CN.md)。修正被动协商、窗口内确认、WLAN 快照、无线分片与应答归属、ID9 主屏和回控启动顺序、媒体首帧与慢写恢复。已核对包内 BUILD_304、WIFI_SNAPSHOT_CHANGED、WIFI_IAP_REPLY_RX、INITIAL_MODES_ACK、HID_MODE_WRITTEN、VIDEO_SOCKET_OPEN、RTSP_STATUS 和五份许可文件。内嵌 HAP 为 6,521,017 字节。

## 303 链路恢复与诊断

已接入 SYN 与数据重传、乱序处理、认证中重启、已验签 5703 的同租约服务发现，以及交接后持续运行的前台蓝牙循环。对重复识别、晚到 4301、热点冲突、MGU 明确声明的车载 EA 会话和本应用播放状态订阅分别处理。未移植无关的 Android 私有服务，不获取其他应用的媒体或导航数据。端点变化或授权失效时停止。详见[认证边界与旧日志缺失证据](AUTH_AUDIT.md#303-链路恢复和持续会话)。

包内已核对 303 的启动、首读、重传、发现、重启、持续业务和异常分类事件，原生库链接 HUKS、指定网络绑定及编码接口。旧日志缺少实际异常和首读结果，仍不能从历史记录唯一归因。未安排运行测试，不能据此断言车辆已恢复连接。

## 302 接入与认证复核

提前提交首读，附件认证时串行连续收包，增加有界缓冲和协商后的空闲 ACK。修正控制版本 1 的识别顺序，处理重复协商、重复端点和 IDC23 无线最终确认。热点声明 4 时按 SAE 申请，禁止回退 PSK。无线认证出站队列清空、相关命令应答完成后才提交绑定。旧日志只能确定蓝牙握手所在的失败区间，见[逐段核查](AUTH_AUDIT.md#302-接入后核查)。

## 301 蓝牙握手修复

300 的四次 IDC23 日志都在 BT_ACCEPTED 后 0–5 毫秒记录 SYSTEM_ERROR 0，没有首个应答写完或链路 ACK。旧版将无数值错误码的未分类异常记为 0，无法从中确定具体抛错点。未进入配对码校验或 Wi-Fi 交接。

[BluetoothTransport.ets](../../apps/harmonyplay-native/entry/src/main/ets/platform/BluetoothTransport.ets) 仅监听安全 RFCOMM。[华为 socket 文档](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/js-apis-bluetooth-socket/) 规定该类型 getMaxTransmitDataSize 返回 0 表示不限长。旧代码会拒绝发送并抛出 IAP2_INVALID_FRAME，这与日志中的通用错误标签不同。301 不再调用该查询，剥离桥接标记后按帧串行异步写入，仍等待真实 ACK。已从打包的 ABC 核对旧调用已移除。不能据此断定旧日志的唯一原因或实车恢复。

## 运行边界

| 功能 | 交付状态 |
|---|---|
| 选车与保存、单图识别本机蓝牙地址、绑定后一键发起连接、取消和退后台释放 | IMPLEMENTED_NOT_DEVICE_VERIFIED |
| 安全 RFCOMM 入站、被动 Detect、SYN 和链路 ACK | IMPLEMENTED_NOT_DEVICE_VERIFIED，仅链路层。IDC23 与 MGU 共用此路径 |
| 本机 HDC 单次授权与只读网络快照、日志滚动和导出 | IMPLEMENTED_NOT_DEVICE_VERIFIED |
| WLAN 本机地址、路由和指定网络绑定读回 | IMPLEMENTED_NOT_DEVICE_VERIFIED，未证实远端可达或解决旧 ENETUNREACH |
| 手机自绘页面、花瓣地图入口、单曲选择与 AVPlayer、外部播放器跳转 | IMPLEMENTED_NOT_DEVICE_VERIFIED |
| iAP2 识别、附件验签、首次配对注册、车机凭据和本轮激活 | IMPLEMENTED_NOT_DEVICE_VERIFIED。原生证书验签、每轮随机挑战、HUKS 签名与 SRP 首次注册已接入，详见[认证核查](AUTH_AUDIT.md) |
| 同一租约的双栈 DNS-SD、邀请、FD 交接及监听释放 | IMPLEMENTED_NOT_DEVICE_VERIFIED，依赖真实热点交接。只使用当前已确认目标和端口 |
| 加密 RTSP、事件、Wi-Fi iAP2 消息收发、协商、时序与控制反馈 | IMPLEMENTED_NOT_DEVICE_VERIFIED。首次和重连均强制 Pair-Verify、SAP 与无线附件证明。部分车机可能不兼容 |
| EGL 驻车桌面、可选镜像、硬编、H.264 和授权 PCM 发送、HID 回控 | IMPLEMENTED_NOT_DEVICE_VERIFIED。限主屏、type 100 PCM 和自有播放器。要求明确资源归属，接收端拒绝或设备缺少所需能力时停止 |
| 端到端投送、车端导航、出声、实际回控 | IMPLEMENTED_NOT_DEVICE_VERIFIED。仅核对源码与构建，未验证协议兼容性或系统许可。导航仍是前台跳转，跨应用时会断开 |
| 第三方全局输入、独立系统虚拟屏、受保护内容、麦克风、后台持续投送及自动重拨 | UNSUPPORTED |

MEDIA_READY 需要实际完成至少两帧视频写入和已选音频的 RTP 提交。之后的 STREAMING 另需收到发送后的加密反馈应答，仅表示发送端进展。TCP 接通、蓝牙 ACK 或本地画面均不会触发这些状态。305 没有设备运行证据。

## 签名及来源

AppScope 保留 com.chenyifan.harmonyplay.nativeprobe。305 为本轮工程选择，未查询后台最高版本。build-profile.json5 的 signingConfigs 为空。DevEco 报 No signingConfig found for product default。对内嵌 HAP 执行官方 verify-app 返回 1，signature not found。未取用 SDK 示例证书或其他应用的密钥。历史云签名流程与测试上传绑定，本轮在上传之前停止。

详细位置见 [源码映射](SOURCE_MAP.md)、[构建](BUILD.md)、[权限](PERMISSIONS.md)、[使用说明](USER_GUIDE_CN.md) 和 [许可](LICENSES.md)。
