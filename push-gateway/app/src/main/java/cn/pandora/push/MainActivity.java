package cn.pandora.push;

import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.List;

/** Configuration screen plus a live view of the connection and its log. */
public final class MainActivity extends android.app.Activity {
    private static final int REQUEST_NOTIFICATIONS = 4301;

    private PushConfig config;
    private EditText serverInput;
    private EditText deviceInput;
    private EditText tokenInput;
    private TextView statusView;
    private TextView logView;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable ticker = new Runnable() {
        @Override
        public void run() {
            refreshStatus();
            refreshLog();
            handler.postDelayed(this, 1000);
        }
    };

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        config = new PushConfig(this);
        Notifier.ensureChannels(this);
        setContentView(buildUi());
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            // Lets an urgent push open this screen over the lock screen and turn the panel on.
            setShowWhenLocked(true);
            setTurnScreenOn(true);
        }
        fillForm();
        requestNotificationPermission();
        showPushedExtra(getIntent());
        // If the user had left push switched on, an app launch is a good moment to restore it.
        if (config.enabled() && config.isConfigured() && !PushService.isRunning()) {
            PushService.start(this);
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        showPushedExtra(intent);
    }

    @Override
    protected void onResume() {
        super.onResume();
        refreshStatus();
        refreshLog();
        handler.removeCallbacks(ticker);
        handler.postDelayed(ticker, 1000);
    }

    @Override
    protected void onPause() {
        handler.removeCallbacks(ticker);
        super.onPause();
    }

    private View buildUi() {
        ScrollView scroll = new ScrollView(this);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(20);
        root.setPadding(pad, pad, pad, pad);
        scroll.addView(root);

        TextView title = new TextView(this);
        title.setText("潘多拉推送");
        title.setTextSize(26);
        title.setTextColor(Color.rgb(25, 49, 48));
        root.addView(title);

        TextView hint = new TextView(this);
        hint.setText("手机与服务器保持一条长连接，管理端发出消息后，这里立刻弹出系统通知。");
        hint.setTextSize(14);
        hint.setTextColor(Color.rgb(98, 118, 116));
        hint.setPadding(0, dp(6), 0, dp(16));
        root.addView(hint);

        statusView = new TextView(this);
        statusView.setTextSize(15);
        statusView.setTextColor(Color.rgb(25, 49, 48));
        statusView.setPadding(dp(14), dp(12), dp(14), dp(12));
        statusView.setBackgroundColor(Color.rgb(238, 245, 243));
        root.addView(statusView, matchWrap());

        serverInput = addField(root, "服务器地址", "http://192.168.1.10:8099",
                InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        deviceInput = addField(root, "设备名（在管理端显示）", "例如 huawei-mate60",
                InputType.TYPE_CLASS_TEXT);
        tokenInput = addField(root, "推送令牌（可留空）", "与服务端 PUSH_TOKEN 一致",
                InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);

        Button save = button("保存配置");
        save.setOnClickListener(view -> saveConfig());
        LinearLayout.LayoutParams saveParams = matchWrap();
        saveParams.topMargin = dp(16);
        root.addView(save, saveParams);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        Button start = button("启动推送");
        start.setOnClickListener(view -> startPush());
        Button stop = button("停止推送");
        stop.setOnClickListener(view -> stopPush());
        row.addView(start, weightWrap());
        row.addView(stop, weightWrap());
        LinearLayout.LayoutParams rowParams = matchWrap();
        rowParams.topMargin = dp(10);
        root.addView(row, rowParams);

        Button battery = button("加入电池优化白名单");
        battery.setOnClickListener(view -> requestIgnoreBatteryOptimizations());
        LinearLayout.LayoutParams batteryParams = matchWrap();
        batteryParams.topMargin = dp(10);
        root.addView(battery, batteryParams);

        Button localTest = button("发送本机测试通知");
        localTest.setOnClickListener(view -> sendLocalTest());
        LinearLayout.LayoutParams localParams = matchWrap();
        localParams.topMargin = dp(10);
        root.addView(localTest, localParams);

        TextView logTitle = new TextView(this);
        logTitle.setText("运行日志");
        logTitle.setTextSize(15);
        logTitle.setTextColor(Color.rgb(25, 49, 48));
        logTitle.setPadding(0, dp(22), 0, dp(6));
        root.addView(logTitle);

        logView = new TextView(this);
        logView.setTextSize(12);
        logView.setTextColor(Color.rgb(70, 88, 86));
        logView.setTypeface(android.graphics.Typeface.MONOSPACE);
        logView.setPadding(dp(10), dp(10), dp(10), dp(10));
        logView.setBackgroundColor(Color.rgb(247, 250, 249));
        logView.setText("暂无日志");
        root.addView(logView, matchWrap());

        Button clear = button("清空日志");
        clear.setOnClickListener(view -> {
            PushLog.clear(this);
            refreshLog();
        });
        LinearLayout.LayoutParams clearParams = matchWrap();
        clearParams.topMargin = dp(10);
        root.addView(clear, clearParams);

        return scroll;
    }

    private void fillForm() {
        serverInput.setText(config.baseUrl());
        deviceInput.setText(config.device());
        tokenInput.setText(config.token());
    }

    private void saveConfig() {
        config.save(serverInput.getText().toString(), deviceInput.getText().toString(),
                tokenInput.getText().toString());
        toast("配置已保存");
        if (PushService.isRunning()) toast("重启推送后新配置生效");
    }

    private void startPush() {
        saveConfig();
        if (!config.isConfigured()) {
            toast("请先填写服务器地址");
            return;
        }
        if (!Notifier.canPost(this)) {
            requestNotificationPermission();
            toast("请允许通知，否则收不到推送");
            return;
        }
        PushService.start(this);
        toast("推送已启动");
        handler.postDelayed(this::refreshStatus, 600);
    }

    private void stopPush() {
        PushService.stop(this);
        toast("推送已停止");
        handler.postDelayed(this::refreshStatus, 600);
    }

    private void sendLocalTest() {
        if (!Notifier.canPost(this)) {
            requestNotificationPermission();
            toast("请先允许通知权限");
            return;
        }
        PushEvent sample = new PushEvent(0L, "local-test", "潘多拉推送测试",
                "这条通知由手机本地直接弹出，说明通知通道正常。", "normal");
        boolean shown = Notifier.showMessage(this, sample);
        toast(shown ? "已弹出测试通知" : "通知被系统拦截");
    }

    private void refreshStatus() {
        String running = PushService.isRunning() ? "运行中" : "未启动";
        String connection = PushService.state();
        String error = PushService.lastError();
        StringBuilder text = new StringBuilder();
        text.append("服务：").append(running)
                .append("　连接：").append(connection)
                .append("\n服务器：").append(config.baseUrl().isEmpty() ? "未配置" : config.baseUrl())
                .append("\n设备名：").append(config.device())
                .append("　已收至 #").append(config.lastSeq());
        if (!error.isEmpty()) text.append("\n最近错误：").append(error);
        if (!Notifier.canPost(this)) text.append("\n通知权限：未开启（收不到消息）");
        statusView.setText(text.toString());
    }

    private void refreshLog() {
        String text = PushLog.read(this);
        logView.setText(text.trim().isEmpty() ? "暂无日志" : text.trim());
    }

    private void showPushedExtra(Intent intent) {
        if (intent == null) return;
        String title = intent.getStringExtra("pushed_title");
        if (title == null) return;
        String body = intent.getStringExtra("pushed_body");
        toast(title + (body == null || body.isEmpty() ? "" : "：" + body));
        intent.removeExtra("pushed_title");
        intent.removeExtra("pushed_body");
    }

    private void requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < 33) return;
        if (checkSelfPermission("android.permission.POST_NOTIFICATIONS")
                == PackageManager.PERMISSION_GRANTED) return;
        List<String> missing = new ArrayList<>();
        missing.add("android.permission.POST_NOTIFICATIONS");
        requestPermissions(missing.toArray(new String[0]), REQUEST_NOTIFICATIONS);
    }

    private void requestIgnoreBatteryOptimizations() {
        PowerManager power = (PowerManager) getSystemService(POWER_SERVICE);
        if (power != null && power.isIgnoringBatteryOptimizations(getPackageName())) {
            toast("已在电池优化白名单中");
            return;
        }
        try {
            Intent intent = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            intent.setData(android.net.Uri.parse("package:" + getPackageName()));
            startActivity(intent);
        } catch (Exception unsupported) {
            try {
                startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
            } catch (Exception ignored) {
                toast("请在系统设置中手动允许后台运行");
            }
        }
    }

    private EditText addField(LinearLayout root, String label, String hint, int inputType) {
        TextView text = new TextView(this);
        text.setText(label);
        text.setTextSize(13);
        text.setTextColor(Color.rgb(98, 118, 116));
        text.setPadding(0, dp(14), 0, dp(4));
        root.addView(text);

        EditText input = new EditText(this);
        input.setHint(hint);
        input.setTextSize(15);
        input.setInputType(inputType);
        input.setSingleLine(true);
        input.setPadding(dp(12), dp(10), dp(12), dp(10));
        input.setBackgroundColor(Color.rgb(240, 244, 243));
        root.addView(input, matchWrap());
        return input;
    }

    private Button button(String text) {
        Button button = new Button(this);
        button.setText(text);
        button.setAllCaps(false);
        button.setTextSize(15);
        button.setGravity(Gravity.CENTER);
        return button;
    }

    private LinearLayout.LayoutParams matchWrap() {
        return new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    private LinearLayout.LayoutParams weightWrap() {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        params.setMargins(dp(4), 0, dp(4), 0);
        return params;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private void toast(String text) {
        Toast.makeText(this, text, Toast.LENGTH_SHORT).show();
    }
}
