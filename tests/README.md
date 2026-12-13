# 测试范围

Node 24 主机上运行 `node --import ./tests/load.mjs --test tests/host.mjs tests/platform.mjs tests/recovery.mjs tests/config.mjs`。加载器只在主机去除类型导入并补全扩展名。platform.mjs 用测试替身调用适配器，不使用真实蓝牙、密钥或网络。synthetic.mjs 只打印虚构报告，不执行上传。阶段循环覆盖 INIT 至 PROJECTION，资源释放另用回调测试。真实计时器、清理失败、设备回收、并发线程、签名 HAP 和实车仍需按 [验收计划](../docs/FIELD_TEST.md) 执行。
