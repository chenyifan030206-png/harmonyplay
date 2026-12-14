# 云端安装与调试验证
　
## 走哪条路径
- 选 DevEco Command Line Tools / Studio **26.0.1.450** 搭配 **HarmonyOS SDK 26.0.1 Release**，按华为文档设置 Linux CLI、JDK 21、Node、ohpm、Hvigor 和 HDC。编译目标为 26.0.1。可兼容的最低版本声明不是对其它系统实际运行的保证。
- **构建**：在 Linux 云端进入本目录，配置已由授权用户获取、验过校验值的官方工具，按安装方式设置 `JAVA_HOME`、`DEVECO_SDK_HOME`、`PATH`。若用官方 CLI 的默认目录结构，也可设 `DEVECO_CLI`。运行 `tools/cloud-build.sh build` 或在 DevEco 中打开本目录后构建 entry 模块。无签名配置时不得把产物称作手机可安装包。
- **安装**：在得到明确授权的官方鸿蒙 7 模拟器或真机上运行。先看 `hdc list targets` 并确认目标的系统版本。使用 DevEco 给该目标生成或配置合法调试签名；真机调试证书和描述文件应覆盖该设备，且应开启并授权 USB 调试。不要把签名密钥、证书或设备序列号放进仓库。
- **启动**：若使用 HDC，只对选定目标运行 `hdc -t "$TARGET" install "$SIGNED_HAP"` 和 `hdc -t "$TARGET" shell aa start -a EntryAbility -b com.chenyifan.harmonyplay.simulator -m entry`；也可用 DevEco Run。记录安装结果、Ability 启动结果及界面流程，不把主机单元测试算成安装验证。

## 模拟器/真机验收
1. 记录系统镜像的版本与 API（须为目标 HarmonyOS 7），并记录 HAP SHA-256 和验签结果。
2. 冷启动后，按 README 的正常路径跑一遍。确认必须手动确认，确认前无虚拟画面。
3. 切换三种屏幕比例，检查折叠/展开或窄宽窗口；确认按钮无裁切、画面不变形。媒体按钮只检查样例状态。
4. 查找超时、拒绝/取消、模拟中断、重连和切后台各跑一遍，核对事件。全程不将任何结果写成实际 CarPlay 上车成功。

## 本轮实测（2026-12-14）
- Dot 云端为 x86_64 Linux。已在云工作区安装 JDK 21，并核对 `javac 21.0.13.1`。Node.js 24 主机测试 **16/16** 通过。
- 华为官方下载中心进入账号登录页，未下载或安装 Linux 版 CLI/HarmonyOS SDK，也未接受相关许可。实际调用构建入口在工具检查阶段停止，未运行 ArkTS 编译，未生成 HAP。
- 云主机没有 `/dev/kvm`，CPU 没有暴露 VMX/SVM，未发现预装鸿蒙镜像或可用 HDC 目标。没有实现云模拟器启动、HAP 安装/调试、手机真机或实车验证。拿到官方 CLI 后可以先验证云端能否编译，但运行验证还要使用能启动对应镜像的环境或被授权的实体鸿蒙 7 设备。
