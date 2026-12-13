# Pura X Max + BMW iDrive 8.5：正式版放行检查

**当前：未达到正式发布条件。没有新的车机可用安装包。**

## 先确认成功案例的手机平台

| 一手来源 | 已知事实 | 不能据此认定 |
| --- | --- | --- |
| [HyperCar #23](https://github.com/fw867/hypercar/issues/23) | 华为 Mate 60、HarmonyOS 4.2（Android 12 API 31）和 BMW iDrive 8.5 的使用者报告过投屏和断连恢复 | 不能外推到原生鸿蒙 7 或卓易通 |
| [HyperCar #39](https://github.com/fw867/hypercar/issues/39) | 三星 SM-S9380 用户报告在 BMW iDrive 8.5 上投屏 | 不是鸿蒙设备 |
| [HyperCar #224](https://github.com/fw867/hypercar/issues/224) | Mate 70 Pro 鸿蒙 7 用户报告 BMW iDrive 7 + CarLife+ 没连上 | 不是同一车机，既不是成功案例，也不能据此证明所有鸿蒙 7 路径都不通 |
| [华为 Pura X Max 规格](https://consumer.huawei.com/cn/phones/pura-x-max/specs/) | Pura X Max 为 HarmonyOS 7；外屏 1848 × 1264、内屏 2584 × 1828 | 屏幕能力不代表容器可访问投屏所需的系统能力 |

[HyperCar](https://github.com/fw867/hypercar) 自绘车机 UI 的 Android 路径需要处于就绪状态的 Shizuku；替代方式需要手机实际提供兼容的系统投屏来源。把 APK 放到同一个下载文件里不会改变 [Shizuku 的启动与授权条件](https://shizuku.rikka.app/guide/setup/)。[华为 Car Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-Guides/car-introduction/) 的 HiCar 状态也不等于无线 CarPlay 会话。**目前没有核验到目标平台能走通的同配置成功记录。**

最有用的下一条证据是已有成功案例的原帖，至少包含手机型号、鸿蒙版本、运行方式（鸿蒙原生、安卓兼容层或旧版安卓兼容鸿蒙）、适用车机版本；如有出画记录更好。无须分享车牌、VIN、蓝牙地址、配对码或原始日志。

## 实测与仿真分开记

新增 Pura X Max 内外屏的横、竖屏参考输入和两种窄槽位组合，均接到通用的软件接收画面。槽位的数值是模拟参数，不是宝马屏幕规格。适配调用的是上游真实矩形计算；FFmpeg 编解码静态合成帧，并不从手机采集画面，不测试 iDrive 协议、车机触控、持续帧率或音频。

最终候选包需要用同一份签名文件在目标手机安装。停车时完成首次连接、音画和触控、内外屏切换/画面适配、两次回连；再对照包 SHA-256 和源提交。目标是一次安装，已有的系统权限弹窗要如实记录；若还要额外独立装包，不能填单安装通过。

```sh
node --test final-gate.test.mjs
node final-gate.mjs final-evidence.json
# 有真实候选后，在集成目录运行：
node final-gate.mjs FIELD_EVIDENCE.json /path/to/verified-package.hap EXPECTED_GIT_COMMIT
```

脚本只核对证据字段、实际包文件的 SHA-256 和扩展名。签名与现场结果须另行查验，不能由布尔值反证；通过脚本只进入人工复核。当前样例须返回 `FINAL_BLOCKED`。不公开原始诊断材料，不发布离车测试 APK 或未签名 HAP 为正式版。
