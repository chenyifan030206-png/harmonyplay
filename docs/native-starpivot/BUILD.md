# Windows Release 构建与 AppTest 交接

## 构建输入

- 从独立分支检出完整仓库到短路径，例如 D:\HPProduct。用 apps/harmonyplay-native 作为 DevEco 工程。旧根目录的工程不参与。
- 使用 DevEco Studio 26.0.1.450 自带 Node、JBR、OHPM、Hvigor、CMake、Ninja、Clang、NDK sysroot 与 HarmonyOS Release SDK 26.0.1.130。目标 26.0.1，最低 6.1.1(24)，phone，arm64-v8a。应用 0.3.5 / 305，entry 内部模块版本跟随模板 1.0.0。
- 需 Rustup 及 1.90.0 Windows GNU 主机工具链，其自带 MinGW 用于编译主机侧依赖。目标静态库通过 OHOS 标准库编译，最终链接由 DevEco 完成。Cargo.lock 锁定依赖，首次构建需要访问 crates.io 和 raw.githubusercontent.com。build-release.ps1 获取冻结 HyperCar 的 mfi2-accessory-ca.pem 和 mfi3-accessory-ca.pem，逐文件核对脚本固定的 SHA-256 后供 Rust 编译。离线可将同一提交、LF 原始字节的两份公开 CA 文件置于 native/hypercar-core/target/hp-trust/。请先执行脚本，单独 cargo build 不会下载证书。

在仓库根目录的 PowerShell 7 执行以下命令。若 Studio 目录不同，替换参数即可。

```powershell
rustup toolchain install 1.90.0-x86_64-pc-windows-gnu --profile minimal --target aarch64-unknown-linux-ohos
./apps/harmonyplay-native/build-release.ps1 -Studio 'D:\HarmonyPlayTools\DevEco-26.0.1.450'
```

脚本先 cargo build --locked，再由 OHPM 安装本地类型包，调用 assembleApp --mode project -p product=default -p buildMode=release --no-daemon。产物在工程目录 build/outputs/default/harmonyplay-native-default-unsigned.app。构建时间等会影响哈希，以 [交付回执](DELIVERY.md) 指定的实际包为准。

## 本轮打包核对

最终 assembleApp 返回 BUILD SUCCESSFUL，42 项中 39 项执行、3 项为最新。保留 42 条 ArkTS 能力适配和异常处理警告，以及 Clang 的未使用工具链参数警告。APP 内仅有一个 entry-default.hap，debug=false，含 ets/modules.abc、libharmonyplay.so、libc++_shared.so、分层图标和 5 份许可文件。源码图层 1024×1024，官方资源工具打包后各为 512×512，历史本地 206 构建相同。未对官方包二次改写，未验证云端图标检查。

使用 SDK native/llvm/bin/llvm-readelf -h -d 确认 AArch64 和 N-API、net_connection、avscreen_capture、venc 等依赖。llvm-nm -D 确认 hp_ingest、hp_auth_start、hp_controller、hp_sign、OH_Huks_GenerateKeyItem、OH_Huks_FinishSession、hp_run、hp_dns_read、hp_open、hp_poll、hp_source、hp_draw、hp_take、hp_avcc_matches 及 recvmsg、eglSwapBuffers、 OH_NetConn_BindSocket、OH_VideoEncoder_Start、OH_AVScreenCapture_StartScreenCaptureWithSurface 链接符号。原生库符号不证明运行时进入了认证和投送。

从 APP 以 ZIP 只读提取 entry-default.hap，使用自带 JBR 和 sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar 的 verify-app 命令，参数为 -inFile、-outCertChain、-outProfile。输出链与描述文件不得入仓。未签名结果已记录在回执。

## 渠道准备

沿用 [历史 #6 仅测试交接](https://github.com/chenyifan030206-png/harmonyplay/blob/41bdf3f3aef5b26e47341ff9ea10fc53faff8a99/.agents/skills/harmonyos-apptest-release/references/release-runbook.md)。本轮没有上传授权，也不建议以受阻构建开展测试。具备授权并满足产品条件后，应先核对同一包名、已有云签身份及最高版本号，再通过 DevEco 的 AppGallery Connect（仅测试）入口完成云签名。上传后才可核对构建号、合法性、图标及邀请测试资格。当前未操作后台、邀请列表、审核或上架。

## 305 内部测试

本轮按用户新增授权仅运行主机单元测试。仓库根目录使用 PowerShell，按上文配置 Rust Windows GNU 和依赖缓存。设置 HP_TYPESCRIPT 为 DevEco 安装目录下 plugins/codelinter/node_modules/typescript/lib/typescript.js 的绝对路径。测试脚本独立于产品打包。

```powershell
node --test docs/native-starpivot/internal/admission.test.cjs
& ./docs/native-starpivot/internal/host.ps1
```

Node 7/7。加载实际 BluetoothTransport.ets 转译结果，用受控回调和时钟覆盖首读断链后重接、非目标、入站与出站竞争、限次停止、MGU 错误、超时和配对撤销。未调用系统蓝牙。Rust 7/7。脚本复制锁文件和原始平台无关模块到独立临时目录，仅在临时 session.rs 末尾引入测试。覆盖自动 M1、异常 TLV 和拒绝状态、非法 SRP 输入、错误服务端证明、无效 M6 签名、两项 H.264 参数解析。未建立真实配对或实车会话，未测试设备、模拟器、AppTest 或已签包。
