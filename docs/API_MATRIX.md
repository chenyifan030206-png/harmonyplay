# 原生接口与权限矩阵

0.1.1 新增 T01–T10 调用点，蓝牙 stateChange、已配对列表、独立 RFCOMM 服务、网络、沙箱、临时资产、Issue 读取和回读见 [手机自检](PHONE_SELF_TEST.md)。新增 Node-API 探针使用 napi_define_properties、napi_get_value_uint32、napi_create_uint32、napi_module_register，仅可选 arm64-v8a 变体。已在商业 SDK 26.0.1.130 下生成并打包 libhpprobe.so，尚未在手机加载。

工程目标 HarmonyOS 26.0.0，最低 6.1.1(24)，手机。已核对 HAP 清单中 targetAPIVersion 260000026 和 minAPIVersion 60101024。标准版未包含动态库。表中链接指向华为文档或 OpenHarmony 官方接口声明快照。后者并非 HarmonyOS 7 商业 SDK 的承诺。API 数字按对应声明版本标注，部分早期重载可能不同。

[权限定义快照](https://github.com/openharmony/security_access_token/blob/17d88bfb36bea6c9370ba919ac41a22d16dd66b3/services/accesstokenmanager/permission_definitions.json) 中 S 表示 normal / system_grant，U 表示 normal / user_grant，省略 ohos.permission. 前缀。实际清单仅有 INTERNET、GET_NETWORK_INFO、GET_WIFI_INFO（预留 Wi-Fi 查询）和 ACCESS_BLUETOOTH。最后一项在前台向用户请求。无 Root、全局输入、媒体采集、读取真实蓝牙地址或持久后台权限。

D 表示非 UI 代码通过 TypeScript 声明比对，– 表示仅研究。C 表示相应调用点通过商业编译，N 表示未测试。编译结果不证明运行时可用性。模拟器与真机均无结果。

|能力|官方 API / 依据|API|权限|第三方可用性、限制和替代|声明|HAP 编译|模拟器|手机|
|---|---|---|---|---|---|---|---|---|
|经典蓝牙发现与配对|[startBluetoothDiscovery / getPairedDevices / pairDevice](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.bluetooth.connection.d.ts)|10|ACCESS_BLUETOOTH U|可申请，用户核准配对，虚拟地址仅留内存|D|C|N|N|
|RFCOMM 客户端|[sppConnect](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.bluetooth.socket.d.ts)|10|ACCESS_BLUETOOTH U|可申请，MGU 不主动拨号|–|N|N|N|
|RFCOMM 服务端|[sppListen / sppAccept / getDeviceId / isConnected](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.bluetooth.socket.d.ts)|10/10/17/22|ACCESS_BLUETOOTH U|可申请，UUID 广播、对端可见性待实测|D|C|N|N|
|蓝牙服务发现|[getRemoteProfileUuids](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.bluetooth.connection.d.ts)|10|ACCESS_BLUETOOTH U + systemapi|普通应用阻塞，SPP 服务注册不能证明对方已发现|–|N|N|N|
|Wi-Fi 连接|[addCandidateConfig / connectToCandidateConfigWithUserAction](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.wifiManager.d.ts)|12/20|SET_WIFI_INFO S|用户确认，候选网络不保证接管，待认证后验证|–|N|N|N|
|Wi-Fi 开关|[isWifiActive](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.wifiManager.d.ts)|13|当前声明无单独要求|普通应用，不能由开关推断已入网|D|C|N|N|
|查询网络|[getAllNets / getNetCapabilities](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.net.connection.d.ts)|8|GET_NETWORK_INFO S|可，VALIDATED 不代表 GitHub 一定可用|D|C|N|N|
|按网绑定|[NetHandle.bindSocket](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.net.connection.d.ts)|9|网络查询 S，套接字 INTERNET S|可，需经交接确认的句柄，仅封装，未接入会话|D|C|N|N|
|TCP / UDP|[constructTCPSocketInstance / constructUDPSocketInstance](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.net.socket.d.ts)|7|INTERNET S|可，尚未建连|–|N|N|N|
|mDNS 发现与注册|[createDiscoveryService / addLocalService](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.net.mdns.d.ts)|10|网络访问 INTERNET S|可评估，多网卡归属须实测，未注册|–|N|N|N|
|C++ 模块|[Node-API / napi_module_register](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/napi-introduction)|基线 24，首版待核|无独立权限|可选探针，NDK 已生成 AArch64 ELF64|–|C|N|N|
|Rust FFI|[C ABI 经 Node-API](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/napi-introduction)|不适用|无独立权限|未选用，需验证目标工具链、依赖及许可|–|N|N|N|
|H.264 硬编|[OH_VideoEncoder_CreateByMime](https://developer.huawei.com/consumer/cn/doc/harmonyos-references-V5/_video_encoder-V5/)|9|无独立权限|需查询硬件能力，按 MIME 创建不保证硬编|–|N|N|N|
|Surface / NativeWindow|[OH_VideoEncoder_GetSurface](https://developer.huawei.com/consumer/cn/doc/harmonyos-references-V5/_video_encoder-V5/)|9|无独立权限|可评估，需正确释放窗口|–|N|N|N|
|音频播放和采集|[createAudioRenderer / createAudioCapturer](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.multimedia.audio.d.ts)|8|播放无，采集 MICROPHONE U|可申请，当前不采集，车机音频未协商|–|N|N|N|
|录屏|[createAVScreenCaptureRecorder](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.multimedia.media.d.ts)|12|系统确认，麦克风另需 U|用户授权，受保护内容受限，首版不使用|–|N|N|N|
|输入注入|[injectTouchEvent / createTouchController](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.multimodalInput.inputEventClient.d.ts)|11/26.0.0|INJECT_INPUT_EVENT system_core / CONTROL_DEVICE system_basic + manual_settings|前者系统，后者需额外资格和手动授权，均不启用，仅规划应用内触控|–|N|N|N|
|虚拟显示|[createVirtualScreen](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.screen.d.ts)|9|CAPTURE_SCREEN system_core|该路径系统受限，改用自绘离屏内容|–|N|N|N|
|前后台|[onForeground / onBackground / onDestroy](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.app.ability.UIAbility.d.ts)|9|无|可，退后台停止，回收不保证 onDestroy|D|C|N|N|
|退出信息|[LaunchParam.lastExitReason](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.app.ability.AbilityConstant.d.ts)|9 起，枚举随版本增加|无|可读取上次原因，关联并非绝对，未知保守处理|D|C|N|N|
|后台任务|[startBackgroundRunning](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.resourceschedule.backgroundTaskManager.d.ts)|9|KEEP_BACKGROUND_RUNNING S|需合规类型、声明和通知，首版关闭|–|N|N|N|
|安全资产|[add / query / remove](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.security.asset.d.ts)|11|应用自身资产无独立权限|设备解锁时使用，不降级存储|D|C|N|N|
|HTTPS|[createHttp / maxRedirects / pathPreference](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.net.http.d.ts)|6/23/23|INTERNET S|保留系统 TLS，蜂窝为偏好，不能强制保证|D|C|N|N|
|沙箱文件|[openSync / writeSync / fsyncSync](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.file.fs.d.ts)|9|自身沙箱无|可，导出经选择器授权|D|C|N|N|
|单调时间|[getUptime(STARTUP)](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.systemDateTime.d.ts)|10|无|可，进程中断不跨重启计算|D|C|N|N|
|摘要|[createMd / updateSync / digestSync](https://github.com/openharmony/interface_sdk-js/blob/8a86234f0d542e5062e24e948652f5a484d90904/api/@ohos.security.cryptoFramework.d.ts)|同步摘要 12|无|可评估，UTF-8 SHA-256|D|C|N|N|

如需复查，取 interface_sdk-js 的 8a86234f0d542e5062e24e948652f5a484d90904 和 TypeScript 5.9.3，运行 tools/check-declarations.ps1。它将非页面 .ets 复制到忽略目录以普通 TS 检查，映射数值别名，跳过声明库自身检查。此步骤不检查 ArkTS 专有限制、ArkUI DSL、资源、签名或运行时权限。
