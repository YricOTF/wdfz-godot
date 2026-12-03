package org.wdfz.diagnostics;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.ComponentCallbacks2;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.os.Build;
import android.os.Process;
import android.util.Log;
import android.view.View;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.Date;
import java.util.Set;

/** Local entry diagnostics and memory pressure notifications for the resident campus. */
public final class WdfzEntryDiagnostics extends GodotPlugin implements ComponentCallbacks2 {
    private static final String TRIM_SIGNAL = "memory_trim_requested";
    private static final int TRIM_HIDDEN = 1;
    private static final int TRIM_PRESSURE = 2;
    private final Context application;
    private int pendingTrim;
    private boolean loopReady;
    private boolean registered;
    private final SharedPreferences notes;
    private final ActivityManager activity;
    private final String packageName;

    public WdfzEntryDiagnostics(Godot godot) {
        super(godot);
        Context context = getContext();
        application = context.getApplicationContext();
        notes = context.getSharedPreferences("campus_entry", Context.MODE_PRIVATE);
        activity = context.getSystemService(ActivityManager.class);
        packageName = context.getPackageName();
    }

    @Override public String getPluginName() { return "WdfzEntryDiagnostics"; }

    @Override public Set<SignalInfo> getPluginSignals() {
        return Collections.singleton(new SignalInfo(TRIM_SIGNAL));
    }

    @Override public View onMainCreate(Activity host) {
        if (!registered) {
            application.registerComponentCallbacks(this);
            registered = true;
        }
        return null;
    }

    @Override public void onMainDestroy() {
        if (registered) {
            application.unregisterComponentCallbacks(this);
            registered = false;
        }
    }

    @Override public synchronized void onGodotMainLoopStarted() {
        loopReady = true;
        if (pendingTrim != 0) emitSignal(TRIM_SIGNAL);
    }

    @Override public synchronized void onGodotTerminating() { loopReady = false; }

    @Override public void onConfigurationChanged(Configuration configuration) {}

    @Override public void onTrimMemory(int level) {
        if (level >= TRIM_MEMORY_MODERATE) requestTrim(TRIM_PRESSURE);
        else if (level >= TRIM_MEMORY_UI_HIDDEN) requestTrim(TRIM_HIDDEN);
        else if (level >= TRIM_MEMORY_RUNNING_LOW) requestTrim(TRIM_PRESSURE);
    }

    @Override public void onLowMemory() { requestTrim(TRIM_PRESSURE); }

    private synchronized void requestTrim(int request) {
        // Keep the strongest request even if no Godot scene is listening yet.
        if (request <= pendingTrim) return;
        pendingTrim = request;
        if (loopReady) emitSignal(TRIM_SIGNAL);
    }

    @UsedByGodot public synchronized int consumeMemoryTrim() {
        int request = pendingTrim;
        pendingTrim = 0;
        return request;
    }

    @UsedByGodot public boolean systemMemoryLow() {
        // Recent Android versions no longer send foreground RUNNING_LOW callbacks.
        // The campus samples this only before allocating a model, at most once per interval.
        ActivityManager.MemoryInfo info = new ActivityManager.MemoryInfo();
        try {
            activity.getMemoryInfo(info);
            return info.lowMemory;
        } catch (RuntimeException ignored) {
            return false; // The optional system query must not interrupt a load.
        }
    }

    @UsedByGodot public void stage(String stage) {
        // Record only transitions during an entry, never a per-frame heartbeat.
        String summary = stage + " · PID " + Process.myPid();
        Log.i("WdfzEntry", summary);
        SharedPreferences.Editor edit = notes.edit().putString("stage", summary)
                .putLong("time", System.currentTimeMillis());
        if (stage.startsWith("load ")) edit.remove("asset");
        edit.apply();
        if (Build.VERSION.SDK_INT >= 30) {
            byte[] bytes = stage.getBytes(StandardCharsets.UTF_8);
            if (bytes.length <= 128) {
                try { activity.setProcessStateSummary(bytes); }
                catch (RuntimeException ignored) { /* Android may rate-limit this optional note. */ }
            }
        }
    }

    @UsedByGodot public void assetIssue(String detail) {
        notes.edit().putString("asset", detail).apply();
    }

    @UsedByGodot public String report() {
        StringBuilder text = new StringBuilder(packageName).append(" · Android ")
                .append(Build.VERSION.RELEASE).append(" · ").append(Build.MANUFACTURER)
                .append(' ').append(Build.MODEL);
        long time = notes.getLong("time", 0);
        if (time != 0) text.append("\n最近入校  ").append(new Date(time)).append("  ").append(notes.getString("stage", ""));
        if (notes.contains("asset")) text.append("\n资源  ").append(notes.getString("asset", ""));
        if (Build.VERSION.SDK_INT < 30) return text.append("\n此系统版本未提供进程退出记录。").toString();
        try {
            boolean found = false;
            for (ApplicationExitInfo exit : activity.getHistoricalProcessExitReasons(packageName, 0, 12)) {
                if (!packageName.equals(exit.getProcessName())) continue;
                found = true;
                text.append("\n").append(new Date(exit.getTimestamp())).append("  PID ").append(exit.getPid())
                        .append("  ").append(reason(exit.getReason())).append(" (").append(exit.getReason())
                        .append(") status=").append(exit.getStatus()).append(" PSS/RSS KiB=")
                        .append(exit.getPss()).append('/').append(exit.getRss());
                byte[] state = exit.getProcessStateSummary();
                if (state != null) text.append(" stage=").append(new String(state, StandardCharsets.UTF_8));
                String detail = exit.getDescription();
                if (detail != null) text.append("  ").append(detail);
            }
            if (!found) text.append("\n系统尚无本应用主进程的退出记录。");
        } catch (RuntimeException e) {
            text.append("\n系统退出记录暂不可读。");
        }
        return text.toString();
    }

    private static String reason(int code) {
        switch (code) {
            case ApplicationExitInfo.REASON_LOW_MEMORY: return "系统回收内存";
            case ApplicationExitInfo.REASON_CRASH_NATIVE: return "原生代码崩溃";
            case ApplicationExitInfo.REASON_CRASH: return "应用异常";
            case ApplicationExitInfo.REASON_ANR: return "无响应";
            case ApplicationExitInfo.REASON_SIGNALED: return "进程收到信号";
            case ApplicationExitInfo.REASON_USER_REQUESTED: return "用户或系统请求退出";
            case ApplicationExitInfo.REASON_EXIT_SELF: return "应用自行退出";
            default: return "系统退出记录";
        }
    }
}
