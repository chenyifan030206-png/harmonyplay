# 无线会话的认证边界与最小移植计划

本轮能确认上游如何分工及哪些依赖尚未建立。尚无 HarmonyOS 发送端完成协议认证的证据。路径前缀和版本见 [协议依赖图](PROTOCOL_DEPENDENCY_MAP.md)。

## 如何解释当前结果

`entry/src/main/ets/platform/Probe.ets` 的 AUTH 分支检查蓝牙对端是否仍在线，随后在本地停止。未发送 iAP2 认证请求，未接收 BMW 的认证裁决。仅凭此处日志无法判断宝马是否愿意接受此手机。旧报告保留原有含义，不能用新错误码追溯推断实车失败。

|结果|允许使用的最低证据|后续判据|
|---|---|---|
|AUTH_UNAVAILABLE（0.1.0 历史）|旧探针在本地终止|归类为实现缺口，不计入认证失败率|
|AUTH_NOT_IMPLEMENTED|当前版本未接入验证器或协议驱动|保持 UNAVAILABLE，交接以后阶段不运行|
|AUTH_DEPENDENCY_UNAVAILABLE|已有驱动，运行时缺少许可、可信来源、支持算法、系统服务或回调|记录缺失类别，不猜测车端行为，不放行|
|AUTH_FAILED|真实协议模块被调用并得到明确拒绝或验证失败|只记录受控分类，区分本地拒绝和车端拒绝，不保存证明数据|
|AUTH_TIMEOUT|已进入真实认证交换并等待预期结果，单调期限届满|不把等待 RFCOMM、准备、取消或通用看门狗超时计为认证超时|

后两项为将来接入的约束。下次接入时为每轮生成不可跨轮复用的内部操作号，只有该操作报告已开始且返回匹配，才接受这两类结果。注入式单元测试只能标 MOCK。

## 缺失依赖的具体位置

1. **蓝牙链路与车机证明。** [K/iap2/Iap2SenderSession.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L341-L398) 会根据控制版本、档案和重入状态选择顺序，识别与认证并非固定先后。[K/iap2/Iap2SenderSession.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Iap2SenderSession.kt#L1360-L1399) 的 MGU 路径由手机检查配件证书及当前交换的应答。[K/iap2/Mfi3AccessoryVerifier.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/iap2/Mfi3AccessoryVerifier.kt#L45-L63) 从 JVM 资源装载受信根，使用 X.509、PKIX 和签名验证。实现者需确认合法来源、用途和更新机制，不能从源码可见性推定资源分发许可。
2. **不同协议层的配对。** [R/pairing.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/pairing.rs#L20-L40) 使用本地身份、对端密钥、SRP、TLV 和会话密码学。[R/airplay.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/airplay.rs#L282-L303) 区分复用已有配对和首次注册。系统蓝牙配对记录没有替代这些身份的语义。若获准实现，应使用系统密钥或安全资产服务，不迁移文件式明文身份，不跨车辆共用密钥。
3. **进一步的通道验证。** [R/airplay.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/airplay.rs#L495-L503) 调用认证模块，[R/auth_setup.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/auth_setup.rs#L61-L66) 调用 Rust 的 verify_mfi_sap，经 [R/lib.rs](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/rust-core/src/lib.rs#L715-L721) 回到 [K/core/RustCoreBridge.kt](https://github.com/fw867/hypercar/blob/65bfd5de919bfa5c4e9ba7f993bd5fcfbcda0985/app/src/main/java/io/github/hypercar/core/RustCoreBridge.kt#L42-L43) 的 Kotlin 验证器。目标平台不能依赖 JNI。若适用的验证步骤需要此能力，必须验证成功才能继续。桥缺失应单独归类，不能当成对端拒绝。
4. **替代库也有缺口。** 审阅 [S/carplay_init.rs](https://github.com/cfraz89/slipstream/blob/c9e010f846d56b132ae05d422f0dac15134fdeef/libslipstream/src/carplay_init.rs#L320-L358) 的应答分支未见完整的证书信任链与签名校验，不能作为可信认证模块。仅隔离研究独立 iap2-proto 的链路语义。未复制证书、挑战、应答、密钥或任何认证素材。
5. **认证以外的阻塞。** 即使验证可用，还缺双向 iAP2 驱动、授权后的入网、车网限定的服务发布与发现、当轮邀请门控、配对状态持久化、会话资源管理以及媒体通路。上游确认某一次车机回连不能排除鸿蒙平台限制。

[Apple MFi FAQ](https://mfi.apple.com/en/faqs) 将 CarPlay、iAP2 和认证组件列入相关技术，公开描述主要针对配件。该说明未直接说明第三方非 Apple 手机模拟发送端可取得哪些权利，也不能据此认定手机必须另购认证芯片。应先向适用权利人或获准合作方核实发送端用途、技术规范、测试范围和所需信任来源，并区分研发许可与再分发许可。源码 GPL 或 MIT 授权不能代替这些核实。未经确认只运行独立的非认证实验，不要求用户提供私钥或车辆认证数据。

## 可执行的移植顺序

|步骤|输入和工具|可验收输出与失败处理|
|---|---|---|
|1. 证明平台边界|官方商业 SDK / NDK、CMake、arm64-v8a。仅传公开版本号、固定测试字节及本轮匿名 ID|确认 HAP 内库的架构和依赖。真机调用、无效长度拒绝和销毁重开各一次。构建、打包和真机往返分开记录，只有往返才证明 P1|
|2. 确认蓝牙语义|离车自检 T02–T04，随后使用获准的独立测试设备，标准应用测试服务和无认证的合成数据|确认服务登记、发现、对端选择、读写、超时取消、晚回调关闭。以该设备通过不能标 P2。只有安全停车的本车试验才单列 BMW 结果|
|3. 抽离纯传输|以合成帧脚本模拟链路，单调时间由测试控制。不读取真实载荷|单包、分片、粘包、重传、窗口饱和、断线重开，比较事件序列与队列水位。未知版本和长度越界立即拒绝，内存有上界。先用 ArkTS 参考实现，达到下述门槛再比较 Rust|
|4. 离车双网|自有无外网 WLAN、可联网的另一网络和自有 TCP / UDP 回显服务|绑定、应答、切网拒绝旧句柄、服务撤销、互联网独立可达分开记。若无法限定服务网卡，标明缺失，不在所有网卡广播|
|5. 验证能力评估|按 [华为证书框架](https://developer.huawei.com/consumer/en/doc/harmonyos-references/js-apis-cert/) 和 [验签接口](https://developer.huawei.com/consumer/en/doc/HarmonyOS-Guides/crypto-rsa-sign-sig-verify/) 检查链、用途、算法及扩展约束。仅使用公开通用密码学测试向量和合成的无效输入|不受信、过期、算法不支持、签名错误、回调缺失必须拒绝并给出正确分类。测试向量不能签发设备身份，禁止输出真实认证通过|
|6. 有条件的车辆阶段|具备已确认授权、可信实现、前置验收和安全停车条件|逐项确认本车入站通信、真实认证结果、入网、邀请或端点、实际会话。每步缺证据即停止，不以媒体或本地页面代替车端证据|

### Rust 可行性门槛

[华为 ABI 文档](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/ohos-abi/) 的 arm64-v8a 是工程 ABI 选择。[Rust 目标说明](https://doc.rust-lang.org/stable/rustc/platform-support/openharmony.html) 的 aarch64-unknown-linux-ohos 是编译目标。后者不提供商业 HarmonyOS SDK，也不能证明可以直接使用其系统库。当前没有取得 Rust 交叉编译、动态链接与真机加载三者同时通过的证据。最小 C++ 模块已通过商业 NDK 构建及 [包内 ABI 核验](BUILD_RECOVERY.md)，待真机运行 T01。暂不把 Rust 设为构建依赖。

- 在本地记录官方 NDK 版本、build/cmake/ohos.toolchain.cmake、Clang、sysroot、链接器、CMake、Ninja 及生成器实际参数。在临时构建进程内做 `rustc -vV`、`cargo -V`、`rustup target list --installed`。无相应 target 或编译环境时停止 Rust 试验。
- 从成功的官方 C++ 详细构建日志核对目标三元组、sysroot、运行库和 ABI。将目标专用链接器配置在临时独立 crate 中，先构建不含外部依赖、只暴露定长整数函数的 staticlib，再由相同官方工具链链接进 N-API 桥。不要使用 Android NDK、JNI、全局 PATH 覆盖或复制 Android .so。
- 固定 Rust 工具链和独立 Cargo.lock，运行 `cargo build --locked --target aarch64-unknown-linux-ohos --release`。对最终 .so 使用配套 llvm-readelf 检查 ELF、架构、导出及动态依赖。先测单向调用、边界错误、并发关闭和设备往返，再逐层引入计时、异步运行时及获准的依赖。每层用 cargo tree 核对特性和许可证。混入 Android 日志、JNI、未授权 fork 或错误 ABI 时拒绝集成。

### 有条件采用的 C ABI 草案

以下是未来的接口契约，不是本轮导出函数。采用 C++ Node-API 作为 ArkTS 与原生实现的唯一桥，协议库不依赖 JVM。若 Rust 验证未通过，同一逻辑可继续由 ArkTS 处理。

|接口意图|契约|
|---|---|
|hp_abi_version / hp_open|返回 32 位版本，结构体带 size 和 version，打开返回不透明会话句柄。显式传匿名会话 ID 和代次，拒绝未知主版本|
|hp_feed / hp_tick|输入为只读字节、显式长度及单调毫秒值。调用期借用，跨调用自行复制。输入上限在 open 时冻结，超限拒绝。禁止抛出跨 ABI 异常|
|hp_poll|由调用方提供输出缓冲和容量。返回事件类型、所需长度与状态。空间不足不移除事件，队列满返回背压，禁止在工作线程直接操作 ArkUI|
|hp_cancel / hp_close|先取消，唤醒等候者，丢弃旧代事件，等待工作线程退出。关闭后清空句柄，重复关闭不释放两次。首个版本由平台持有全部 Socket，协议层只借用字节，不共享 FD 所有权|

协议事件与诊断通道分离，前者可承载内部数据，后者只接收白名单字段，例如类型、长度、结果、阶段、耗时和计数。禁止通过实验 JSON 指定验证器、权限、证书、密钥或动态库。
