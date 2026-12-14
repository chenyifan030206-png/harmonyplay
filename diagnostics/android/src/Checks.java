package com.chenyifan.harmonyplay.probe;

import android.Manifest;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Build;
import android.os.Debug;
import android.provider.Settings;
import java.util.UUID;
import rikka.shizuku.Shizuku;
import static com.chenyifan.harmonyplay.probe.Report.Key.*;
import static com.chenyifan.harmonyplay.probe.Report.Value.*;

final class Checks {
    private Checks() {}

    static void basics(Context c, Report r) {
        PackageManager pm = c.getPackageManager();
        try {
            r.put(DEV_SETTINGS, new Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)
                    .resolveActivity(pm) != null ? VISIBLE : NOT_VISIBLE);
        } catch (RuntimeException e) { r.put(DEV_SETTINGS, UNKNOWN); }
        r.put(JAVA_DEBUGGER, Debug.isDebuggerConnected() ? YES : NO);
        // ADB_ENABLED is USB-only and masked to zero for third-party apps.
        // Neither a settings activity nor Debug.isDebuggerConnected() proves an ADB endpoint.
        try {
            pm.getApplicationInfo("moe.shizuku.privileged.api", 0);
            r.put(MANAGER, VISIBLE);
        } catch (PackageManager.NameNotFoundException e) { r.put(MANAGER, NOT_VISIBLE); }
        catch (RuntimeException e) { r.put(MANAGER, UNKNOWN); }
        shizuku(r);
        bluetooth(c, r);
        try {
            ConnectivityManager cm = c.getSystemService(ConnectivityManager.class);
            if (cm == null) { r.put(DEFAULT_WIFI, UNAVAILABLE); return; }
            Network defaultNetwork = cm.getActiveNetwork();
            NetworkCapabilities caps = cm.getNetworkCapabilities(defaultNetwork);
            r.put(DEFAULT_WIFI, defaultNetwork == null ? NO_DEFAULT : caps == null ? UNKNOWN
                    : caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ? YES : NO);
        } catch (SecurityException denied) { r.put(DEFAULT_WIFI, DENIED); }
        catch (RuntimeException e) { r.put(DEFAULT_WIFI, UNKNOWN); }
    }

    static void shizuku(Report r) {
        r.put(SELF_GRANT, UNTESTED);
        try {
            boolean alive = Shizuku.pingBinder();
            r.put(BINDER, alive ? REACHABLE : UNREACHABLE);
            if (!alive) return;
            if (Shizuku.isPreV11()) { r.put(SELF_GRANT, NOT_EXPOSED); return; }
            boolean granted = Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED;
            if (Shizuku.pingBinder()) r.put(SELF_GRANT, granted ? GRANTED : NOT_GRANTED);
            else r.put(BINDER, UNREACHABLE);
        } catch (RuntimeException | LinkageError e) {
            r.put(BINDER, UNKNOWN);
            r.put(SELF_GRANT, UNKNOWN);
        }
    }

    static void bluetooth(Context c, Report r) {
        try {
            // Public API surface only: do not create a remote peer, scan, advertise or listen.
            BluetoothDevice.class.getMethod("createRfcommSocketToServiceRecord", UUID.class);
            BluetoothAdapter.class.getMethod("listenUsingRfcommWithServiceRecord", String.class, UUID.class);
            r.put(RFCOMM_API, API_ONLY);
        } catch (ReflectiveOperationException | RuntimeException | LinkageError e) {
            r.put(RFCOMM_API, NOT_VISIBLE);
        }
        try {
            BluetoothManager manager = c.getSystemService(BluetoothManager.class);
            BluetoothAdapter adapter = manager == null ? null : manager.getAdapter();
            if (adapter == null || !c.getPackageManager().hasSystemFeature(PackageManager.FEATURE_BLUETOOTH)) {
                r.put(CLASSIC_BT, UNAVAILABLE);
                r.put(DISCOVERABLE, UNTESTED);
                return;
            }
            if (Build.VERSION.SDK_INT >= 31 && c.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                    != PackageManager.PERMISSION_GRANTED) {
                r.put(CLASSIC_BT, NEEDED);
                r.put(DISCOVERABLE, NEEDED);
                return;
            }
            if (!adapter.isEnabled()) {
                r.put(CLASSIC_BT, OFF);
                r.put(DISCOVERABLE, UNTESTED);
                return;
            }
            r.put(CLASSIC_BT, YES);
            if (Build.VERSION.SDK_INT >= 31 && c.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN)
                    != PackageManager.PERMISSION_GRANTED) {
                r.put(DISCOVERABLE, NEEDED);
                return;
            }
            int mode = adapter.getScanMode();
            r.put(DISCOVERABLE, mode == BluetoothAdapter.SCAN_MODE_CONNECTABLE_DISCOVERABLE ? YES
                    : mode == BluetoothAdapter.SCAN_MODE_CONNECTABLE || mode == BluetoothAdapter.SCAN_MODE_NONE ? NO : UNKNOWN);
        } catch (SecurityException denied) {
            r.put(CLASSIC_BT, DENIED);
            r.put(DISCOVERABLE, DENIED);
        } catch (RuntimeException | LinkageError e) {
            r.put(CLASSIC_BT, UNKNOWN);
            r.put(DISCOVERABLE, UNKNOWN);
        }
    }
}
