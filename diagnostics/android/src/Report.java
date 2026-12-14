package com.chenyifan.harmonyplay.probe;

import java.util.EnumMap;
import java.util.Locale;

/** UI-thread only. No arbitrary input (not even exception text) in export. */
final class Report {
    enum Key {
        DEV_SETTINGS("开发设置入口"), JAVA_DEBUGGER("本应用 Java 调试器"), ADB_PAIRING("无线 ADB 配对服务"),
        MANAGER("Shizuku 管理器"), BINDER("Shizuku Binder"), SELF_GRANT("仅本诊断应用授权"),
        CLASSIC_BT("经典蓝牙"), DISCOVERABLE("当前可发现"), RFCOMM_API("RFCOMM 接口"), RFCOMM_LINK("RFCOMM 建链"),
        DEFAULT_WIFI("默认网络含 Wi-Fi"), TCP_LOOPBACK("本机 TCP 往返"),
        AVC_HW("H.264 硬件编码"), AVC_OUTPUT("H.264 样本输出"),
        OWN_CANVAS("本机画面绘制"), OWN_TOUCH("本机触摸"),
        MIC("短时采集"), PLAYBACK("测试音播放进度"), LIFECYCLE("前后台切换");
        final String label;
        Key(String label) { this.label = label; }
    }

    enum Value {
        UNTESTED("未测"), RUNNING("检测中"), YES("是"), NO("否"),
        NOT_EXPOSED("公开接口无法验证"), VISIBLE("可见"), NOT_VISIBLE("未见，可能受限"),
        REACHABLE("可达"), UNREACHABLE("此次不可达"), UNKNOWN("未知"), GRANTED("已授权"),
        NOT_GRANTED("未授权"), NEEDED("请手动允许"), DENIED("权限受限"), OFF("未开启"),
        UNAVAILABLE("环境未提供"), FAILED("未通过"), PASS("通过"), API_ONLY("仅接口存在"),
        NO_DEFAULT("无默认网络"), NOT_REPORTED("系统未报告硬编"),
        UNSUITABLE("不支持本测试格式"), UNCLASSIFIED("系统无法区分软硬编"),
        HW("硬编产出数据"), SW("非硬编产出数据"), AVC("软硬类型未知，有输出"),
        SILENT("仅收到全零样本"), HAS_SAMPLES("收到非零样本"), INTERRUPTED("已中止"),
        STOPPED("已离开前台"), RETURNED("同一实例已返回");
        final String label;
        Value(String label) { this.label = label; }
    }

    private final EnumMap<Key,Value> values = new EnumMap<>(Key.class);
    private final int api;
    private final String abi, release;

    Report(int api, String release, String abi) {
        this.api = api >= 1 && api <= 999 ? api : 0;
        this.release = release != null && release.matches("[0-9]{1,2}([.][0-9]{1,2}){0,2}") ? release : "unknown";
        this.abi = abi != null && abi.matches("arm64-v8a|armeabi-v7a|armeabi|x86_64|x86|mips64|mips|riscv64") ? abi : "unknown";
        for (Key k : Key.values()) values.put(k, Value.UNTESTED);
        put(Key.ADB_PAIRING, Value.NOT_EXPOSED);
    }

    void put(Key k, Value v) { if (v != null) values.put(k, v); }
    Value get(Key k) { return values.get(k); }

    String heading() { return "Android " + release + "  ·  API " + api + "  ·  " + abi; }

    String text() {
        StringBuilder b = new StringBuilder();
        for (Key k : Key.values()) b.append(k.label).append("：").append(get(k).label).append('\n');
        return b.toString().trim();
    }

    String json() {
        StringBuilder b = new StringBuilder("{\n  \"schema\": \"hp.android.probe.1\",\n  \"scope\": \"android_local\",");
        b.append("\n  \"api\": ").append(api)
            .append(",\n  \"release\": \"").append(release)
            .append("\",\n  \"abi\": \"").append(abi).append('"');
        for (Key k : Key.values()) {
            b.append(",\n  \"").append(k.name().toLowerCase(Locale.ROOT))
                .append("\": \"").append(get(k).name()).append('"');
        }
        return b.append("\n}").toString();
    }
}
