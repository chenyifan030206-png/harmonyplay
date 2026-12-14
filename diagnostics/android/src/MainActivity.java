package com.chenyifan.harmonyplay.probe;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import rikka.shizuku.Shizuku;
import static com.chenyifan.harmonyplay.probe.Report.Key.*;
import static com.chenyifan.harmonyplay.probe.Report.Value.*;

public final class MainActivity extends Activity {
    private static final int BT = 1, AUDIO = 2;
    private final ExecutorService probes = Executors.newSingleThreadExecutor();
    private final ExecutorService sounds = Executors.newSingleThreadExecutor();
    private final Shizuku.OnBinderReceivedListener received = this::refreshBinder;
    private final Shizuku.OnBinderDeadListener dead = this::refreshBinder;
    private Report report;
    private LinearLayout layout;
    private Pattern pattern;
    private TextView results;
    private Button run;
    private Future<?> audio;
    private Report.Key pendingAudio;
    private boolean foreground, stopped;
    private int soundEpoch;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        report = new Report(Build.VERSION.SDK_INT, Build.VERSION.RELEASE,
                Build.SUPPORTED_ABIS.length == 0 ? null : Build.SUPPORTED_ABIS[0]);
        ScrollView page = new ScrollView(this);
        page.setBackgroundColor(0xfff7faff);
        page.setOnApplyWindowInsetsListener((v, insets) -> {
            v.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                         insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(16);
        layout.setPadding(pad, pad, pad, pad);
        page.addView(layout);
        title("HarmonyPlay 0.2.0 · 环境诊断");
        text(report.heading(), 16);
        text("这里只测 Android 环境。彩条、帧率和触摸都来自本机，不代表已连上宝马。", 15);
        pattern = new Pattern(this, () -> update(OWN_CANVAS, PASS), () -> update(OWN_TOUCH, PASS));
        layout.addView(pattern, ViewGroup.LayoutParams.MATCH_PARENT, dp(156));
        run = button("检测环境、回环和 H.264", this::runTests);
        button("读取蓝牙状态（可选）", this::askBluetooth);
        button("播放轻声测试音（约 0.25 秒）", () -> audio(PLAYBACK));
        button("麦克风采样（最多 0.7 秒，不保存）", this::askMic);
        button("预览诊断结果并选择是否复制", this::preview);
        title("本次结果");
        results = text(report.text(), 16);
        title("使用说明");
        text("1. 驻车后打开应用，点彩条，再点“检测环境”。系统版本是 Android 运行环境报告的值，不是外层鸿蒙版本。", 15);
        text("2. 可选蓝牙读取需要“附近的设备”权限，不扫描、不改可发现状态。RFCOMM 仅查接口，本机 TCP 不访问车机。", 15);
        text("3. 测试音先调低音量。麦克风只统计是否有非零样本，不保存或传输。回桌面再打开，可查看同一页面是否返回。", 15);
        text("4. Shizuku 仅查 Binder 和本应用的授权，不读 HyperCar 授权。跳回鸿蒙设置时不用反复配对。设置入口、Java 调试器都不能证明无线 ADB 可用。", 15);
        text("5. 复制前核对预览；不含触摸位置、录音、设备标识或网络名称。本应用不会自动上传。", 15);
        setContentView(page);
        Shizuku.addBinderReceivedListenerSticky(received);
        Shizuku.addBinderDeadListener(dead);
    }

    private int dp(int n) { return Math.round(n * getResources().getDisplayMetrics().density); }
    private TextView text(String s, int size) {
        TextView v = new TextView(this);
        v.setTextColor(0xff182e4a);
        v.setTextSize(size);
        v.setText(s);
        v.setPadding(0, dp(5), 0, dp(6));
        layout.addView(v);
        return v;
    }
    private void title(String s) { text(s, 21).setTypeface(Typeface.DEFAULT_BOLD); }
    private Button button(String s, Runnable operation) {
        Button b = new Button(this);
        b.setAllCaps(false);
        b.setText(s);
        b.setOnClickListener(v -> operation.run());
        layout.addView(b, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        return b;
    }
    private void update(Report.Key k, Report.Value v) {
        if (isDestroyed()) return;
        report.put(k, v);
        refresh();
    }
    private void refresh() { results.setText(report.text()); }
    private void refreshBinder() {
        if (isDestroyed()) return;
        Checks.shizuku(report);
        refresh();
    }

    private void runTests() {
        Checks.basics(this, report);
        run.setEnabled(false);
        report.put(TCP_LOOPBACK, RUNNING);
        report.put(AVC_HW, RUNNING);
        report.put(AVC_OUTPUT, RUNNING);
        refresh();
        probes.submit(() -> {
            Report.Value tcp;
            try { tcp = LocalTcp.roundTrip() ? PASS : FAILED; }
            catch (SecurityException denied) { tcp = DENIED; }
            catch (Exception e) { tcp = FAILED; }
            final Report.Value status = tcp;
            runOnUiThread(() -> update(TCP_LOOPBACK, status));
            AvcProbe result = AvcProbe.run();
            runOnUiThread(() -> {
                if (isDestroyed()) return;
                report.put(AVC_HW, result.hardware);
                report.put(AVC_OUTPUT, result.output);
                run.setEnabled(true);
                refresh();
                note("检测结束，请查看下方结果");
            });
        });
    }
    private void askBluetooth() {
        if (Build.VERSION.SDK_INT >= 31 && (checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED || checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN)
                != PackageManager.PERMISSION_GRANTED)) {
            try { requestPermissions(new String[]{Manifest.permission.BLUETOOTH_CONNECT,
                    Manifest.permission.BLUETOOTH_SCAN}, BT); }
            catch (RuntimeException e) { update(CLASSIC_BT, DENIED); update(DISCOVERABLE, DENIED); }
        } else { Checks.bluetooth(this, report); refresh(); }
    }
    private void askMic() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            try { requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, AUDIO); }
            catch (RuntimeException e) { update(MIC, DENIED); }
        } else audio(MIC);
    }
    @Override public void onRequestPermissionsResult(int id, String[] names, int[] grants) {
        super.onRequestPermissionsResult(id, names, grants);
        if (id == BT) {
            Checks.bluetooth(this, report);
            if (report.get(CLASSIC_BT) == NEEDED) report.put(CLASSIC_BT, DENIED);
            if (report.get(DISCOVERABLE) == NEEDED) report.put(DISCOVERABLE, DENIED);
            refresh();
        } else if (id == AUDIO) {
            if (grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED) {
                note("已允许，请再点一次麦克风按钮开始采样");
            } else update(MIC, DENIED);
        }
    }
    private void audio(Report.Key key) {
        if (!foreground || pendingAudio != null) { note("请稍后再试"); return; }
        pendingAudio = key;
        int epoch = ++soundEpoch;
        update(key, RUNNING);
        audio = sounds.submit(() -> {
            Report.Value result = key == MIC ? AudioProbe.mic() : AudioProbe.tone();
            runOnUiThread(() -> {
                if (isDestroyed() || soundEpoch != epoch) return;
                pendingAudio = null;
                update(key, result);
                note(key.label + "：" + result.label);
            });
        });
    }
    private void note(String s) {
        if (foreground) Toast.makeText(this, s, Toast.LENGTH_SHORT).show();
    }
    private void preview() {
        String snapshot = report.json();
        new AlertDialog.Builder(this).setTitle("仅本机结果 · 不会上传")
            .setMessage(snapshot).setNegativeButton("返回", null)
            .setPositiveButton("确认复制", (dialog, which) -> {
                try {
                    getSystemService(ClipboardManager.class).setPrimaryClip(
                            ClipData.newPlainText("HarmonyPlay", snapshot));
                    note("已复制预览内容");
                } catch (RuntimeException e) { note("系统未允许复制"); }
            }).show();
    }
    @Override protected void onResume() {
        super.onResume();
        foreground = true;
        pattern.setTicking(true);
        Checks.basics(this, report);
        if (stopped) report.put(LIFECYCLE, RETURNED);
        stopped = false;
        refresh();
    }
    @Override protected void onPause() {
        foreground = false;
        pattern.setTicking(false);
        if (pendingAudio != null) {
            ++soundEpoch;
            audio.cancel(true);
            update(pendingAudio, INTERRUPTED);
            pendingAudio = null;
        }
        super.onPause();
    }
    @Override protected void onStop() {
        stopped = true;
        update(LIFECYCLE, STOPPED);
        super.onStop();
    }
    @Override protected void onDestroy() {
        Shizuku.removeBinderReceivedListener(received);
        Shizuku.removeBinderDeadListener(dead);
        probes.shutdownNow();
        sounds.shutdownNow();
        super.onDestroy();
    }
}
