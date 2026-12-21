# 交付回执 · 0.3.0（300）

**BLOCKED_AUTH_PROVIDER · BLOCKED_SIGNING**。工程已编译、链接和打包。当前没有可直接安装的签名包，也没有车机投送能力。未执行设备、模拟器、实车或额外运行测试，未上传 AppTest，未合并或发行。

[唯一未签名 Release APP](artifacts/HarmonyPlay-300-BLOCKED-unsigned.app) · 1,207,967 字节

| 对象 | SHA-256 |
|---|---|
| APP | `a156dbfc1c01fd143755bb8a7d0069e40d2908cd1bdaae4344f6f0160d407e3b` |
| 内含 entry-default.hap | `80d2e25072ea44aa46ce3ea23316ecc296eaedafa69694843972c715e71e1abc` |

对应 Git 提交为本文件与产物首次一起加入的提交，可运行 `git log -1 --format=%H --diff-filter=A -- docs/native-starpivot/artifacts/HarmonyPlay-300-BLOCKED-unsigned.app`。完整 SHA 同时记录在 Draft PR。源码由暂存索引导出到独立短路径，构建后逐文件比对，只有 OHPM 重写的锁文件有 CRLF 与 LF 差异。

## 运行边界

| 功能 | 交付状态 |
|---|---|
| 系统配对目标选择、保存、手动连接及重连、取消和退后台释放 | IMPLEMENTED_NOT_DEVICE_VERIFIED |
| 安全 RFCOMM 入站、被动 Detect、SYN 和链路 ACK | IMPLEMENTED_NOT_DEVICE_VERIFIED，仅链路层。IDC23 与 MGU 共用此路径 |
| 本机 HDC 单次授权与只读网络快照、日志滚动和导出 | IMPLEMENTED_NOT_DEVICE_VERIFIED |
| WLAN 本机地址、路由和指定网络绑定读回 | IMPLEMENTED_NOT_DEVICE_VERIFIED，未证实远端可达或解决旧 ENETUNREACH |
| 手机自绘页面、花瓣地图入口、单曲选择与 AVPlayer、外部播放器跳转 | IMPLEMENTED_NOT_DEVICE_VERIFIED |
| iAP2 识别和认证、车机凭据和本轮激活 | BLOCKED_AUTH_PROVIDER。CarSessionCoordinator.ets:68 明确终止。缺少获授权的发送端身份和可用的证书验证实现 |
| 指定网卡发现、邀请、RTSP 传输及引擎回调 | BLOCKED。未完成同租约 mDNS、控制通道、FD 交接和 Rust 事件分发。WifiLeaseManager.acquire、WifiLease::open 没有来自车机的调用链 |
| 屏幕、内录、车端导航及音乐、MEDIA_READY 与 STREAMING | BLOCKED。编码和采集模块已编译，未开放启动入口。自绘桌面到编码 Surface、媒体发送、回控、断线自动恢复尚未接通。单独补齐签名或认证仍不足以投送 |
| 独立系统虚拟屏、全局触摸、第三方私有数据与受保护内容录制 | UNSUPPORTED |

## 签名及来源

AppScope 保留 com.chenyifan.harmonyplay.nativeprobe。300 为本轮工程选择，未查询后台最高版本。build-profile.json5 的 signingConfigs 为空。DevEco 报 No signingConfig found for product default。对内嵌 HAP 执行官方 verify-app 返回 1，signature not found。未取用 SDK 示例证书或其他应用的密钥。历史云签名流程与测试上传绑定，本轮在上传之前停止。

详细位置见 [源码映射](SOURCE_MAP.md)、[构建](BUILD.md)、[权限](PERMISSIONS.md)、[使用说明](USER_GUIDE_CN.md) 和 [许可](LICENSES.md)。
