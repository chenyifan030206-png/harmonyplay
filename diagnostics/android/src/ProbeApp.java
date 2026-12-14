package com.chenyifan.harmonyplay.probe;

import android.app.Application;
import android.content.Context;
import rikka.shizuku.ShizukuProvider;

public final class ProbeApp extends Application {
    @Override protected void attachBaseContext(Context base) {
        super.attachBaseContext(base);
        // Before providers are created. Never auto-initialize Sui.
        ShizukuProvider.disableAutomaticSuiInitialization();
    }
}
