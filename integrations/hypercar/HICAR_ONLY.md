# 仅有原厂 HiCar 的手机：适配结论

适配对象为 HarmonyOS 7 的原生手机，手机有系统 HiCar，没有 CarLife+、CarWith、Car+。这不是之前 Android 的「已装系统来源」分支。

## 能使用的功能

- 原生 HarmonyPlay 首页新增「查看原厂 HiCar 状态」。只有用户点按才调用华为公开 Car Kit 接口；只显示连接状态，不留存显示 ID、车机身份或原始返回数据。界面把空闲、权限不可用和系统不支持分开；不把 HiCar 已连接写成 CarPlay 已连接。
- 原厂 HiCar 需要兼容的车端。华为当前前装宝马清单列出 2027 新世代 iX3；不能凭 iDrive 8.5 这个版本号推定支持，也不把清单当成对其他车端配置的绝对否定。以车端菜单和实际配置为准。
- HyperCar 在固定上游支持 Android 自绘、CarWith/Car+ 和 CarLife+ 来源，未见把手机原厂 HiCar 直接用作 HyperCar 输入的实现。自绘界面原本使用经用户授权的 Shizuku。仅从 APK 可以启动不能推定卓易通能提供同等服务或系统能力。
- HarmonyOS 原生普通 HAP 采用公开接口；不把 Android Shizuku 的后台权限、车机认证或虚拟屏控制当作可以通过打包自动获得。当前原生项目仍未接入获准的 CarPlay 发送端认证和媒体会话，尚无 Pura X Max + CarPlay-only 车机可用整包。旧 PhoneLab 不作为交付。

## 验证

云电脑执行原生工程主机测试 65 项通过，含 3 项 HiCar 状态解释用例。未运行商业 DevEco 编译或真机；华为 Car Kit 文档注明不支持模拟器。此前 PR 的 6 种屏幕仿真属于媒体几何测试，不是 Car Kit 运行证据。

## 参考

- [Pura X Max 参数](https://consumer.huawei.com/cn/phones/pura-x-max/specs/)
- [HiCar 支持车型](https://consumer.huawei.com/cn/phones/hicar/available-car/)
- [Car Kit 能力与限制](https://developer.huawei.com/consumer/cn/doc/harmonyos-Guides/car-introduction/)
- [系统连接状态 API](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/car-smartmobilitycommon/)
- [开放应用权限](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/permissions-for-all)
- [HyperCar 固定上游](https://github.com/fw867/hypercar/tree/dab26c9dc12ae57f9f6422b5421d6aab0d9615bc)
- [Shizuku 官方使用说明](https://shizuku.rikka.app/guide/setup/)
