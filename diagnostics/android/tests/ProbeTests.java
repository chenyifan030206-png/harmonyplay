package com.chenyifan.harmonyplay.probe;

import java.util.Locale;
import static com.chenyifan.harmonyplay.probe.Report.Key.*;
import static com.chenyifan.harmonyplay.probe.Report.Value.*;

public final class ProbeTests {
    static int count;
    static void ok(String title, boolean condition) {
        if (!condition) throw new AssertionError(title);
        System.err.println("PASS JVM " + title);
        ++count;
    }
    public static void main(String[] args) throws Exception {
        Locale.setDefault(new Locale("tr", "TR"));
        Report r = new Report(35, "15.0.1", "arm64-v8a");
        ok("test metadata", r.heading().equals("Android 15.0.1  ·  API 35  ·  arm64-v8a"));
        ok("no initial claim of Shizuku", r.get(BINDER) == UNTESTED && r.get(SELF_GRANT) == UNTESTED);
        ok("no ADB inference", r.get(ADB_PAIRING) == NOT_EXPOSED);
        ok("not a transport test", r.get(RFCOMM_LINK) == UNTESTED && !r.json().contains("FIRST_FRAME"));
        ok("locale-independent key names", r.json().contains("\"default_wifi\""));
        Report malformed = new Report(123456, "15.0\"},\"ssid\":\"x", "test@example.invalid");
        ok("malformed input excluded", malformed.heading().equals("Android unknown  ·  API 0  ·  unknown")
            && !malformed.json().contains("ssid") && !malformed.json().contains("@"));
        ok("null metadata excluded", new Report(-1,null,null).json().contains("\"abi\": \"unknown\""));
        r.put(OWN_TOUCH, PASS);
        r.put(OWN_CANVAS, PASS);
        ok("local input does not imply remote success", r.get(RFCOMM_LINK) == UNTESTED && r.get(AVC_HW) == UNTESTED);
        String before = r.json();
        r.put(MIC, DENIED);
        ok("preview snapshot immutable", before.contains("\"mic\": \"UNTESTED\"") && r.json().contains("\"mic\": \"DENIED\""));
        ok("TCP round-trip on host", LocalTcp.roundTrip());
        System.err.println(count + " JVM tests passed");
        System.out.println(r.json());
    }
}
