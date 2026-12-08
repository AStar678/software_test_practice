package cn.pandora.smsgateway;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.PowerManager;
import android.provider.Settings;
import android.text.InputType;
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

/** Operator screen: configure the gateway, start it, and read what it just did. */
public final class MainActivity extends Activity {
    private static final int REQUEST_PERMISSIONS = 2001;

    private GatewayConfig config;
    private TextView statusView;
    private TextView logView;
    private EditText serverInput;
    private EditText tokenInput;
    private EditText slotInput;
    private EditText pollInput;
    private EditText testPhoneInput;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        config = new GatewayConfig(this);
        setContentView(buildUi());
        fillForm();
        requestNeededPermissions();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (config.enabled() && config.isConfigured() && hasSmsPermission() && !GatewayService.isRunning()) GatewayService.start(this);
        refreshStatus();
        refreshLog();
    }

    private View buildUi() {
        ScrollView scroll = new ScrollView(this);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(20);
        root.setPadding(pad, pad, pad, pad);
        scroll.addView(root);

        TextView title = new TextView(this);
        title.setText("合同短信网关");
        title.setTextSize(26);
        title.setTextColor(Color.rgb(25, 49, 48));
        root.addView(title);

        TextView hint = new TextView(this);
        hint.setText("专用手机常驻运行，只执行管理端下发的短信任务。");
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

        serverInput = addField(root, "服务器地址", "http://192.168.1.10:8080",
                InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        tokenInput = addField(root, "网关令牌", "与服务端 pandora.sms.gateway-token 一致",
                InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        slotInput = addField(root, "短信订阅 ID（-1 = 系统默认卡）", "-1",
                InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_SIGNED);
        pollInput = addField(root, "轮询间隔（秒）", "5", InputType.TYPE_CLASS_NUMBER);

        Button save = button("保存配置");
        save.setOnClickListener(view -> saveConfig());
        LinearLayout.LayoutParams saveParams = matchWrap();
        saveParams.topMargin = dp(16);
        root.addView(save, saveParams);

        root.addView(divider());

        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        Button start = button("启动网关");
        start.setOnClickListener(view -> startGateway());
        Button stop = button("停止网关");
        stop.setOnClickListener(view -> stopGateway());
        LinearLayout.LayoutParams firstParams = new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        firstParams.rightMargin = dp(6);
        actions.addView(start, firstParams);
        actions.addView(stop, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        root.addView(actions, matchWrap());

        Button battery = button("加入电池优化白名单");
        battery.setOnClickListener(view -> requestIgnoreBatteryOptimizations());
        LinearLayout.LayoutParams batteryParams = matchWrap();
        batteryParams.topMargin = dp(8);
        root.addView(battery, batteryParams);

        root.addView(divider());

        testPhoneInput = addField(root, "测试号码（直接调用本机发送，不进队列）", "13800000000",
                InputType.TYPE_CLASS_PHONE);
        Button test = button("发送测试短信");
        test.setOnClickListener(view -> sendTest());
        LinearLayout.LayoutParams testParams = matchWrap();
        testParams.topMargin = dp(12);
        root.addView(test, testParams);

        root.addView(divider());

        TextView logTitle = new TextView(this);
        logTitle.setText("运行日志");
        logTitle.setTextSize(15);
        logTitle.setTextColor(Color.rgb(25, 49, 48));
        root.addView(logTitle);

        logView = new TextView(this);
        logView.setTextSize(12);
        logView.setTypeface(Typeface.MONOSPACE);
        logView.setTextColor(Color.rgb(60, 80, 78));
        logView.setPadding(dp(12), dp(10), dp(12), dp(10));
        logView.setBackgroundColor(Color.rgb(248, 250, 249));
        LinearLayout.LayoutParams logParams = matchWrap();
        logParams.topMargin = dp(8);
        root.addView(logView, logParams);

        Button clear = button("清空日志");
        clear.setOnClickListener(view -> {
            GatewayLog.clear(this);
            refreshLog();
        });
        LinearLayout.LayoutParams clearParams = matchWrap();
        clearParams.topMargin = dp(8);
        root.addView(clear, clearParams);

        return scroll;
    }

    private EditText addField(LinearLayout root, String label, String hint, int inputType) {
        TextView caption = new TextView(this);
        caption.setText(label);
        caption.setTextSize(13);
        caption.setTextColor(Color.rgb(98, 118, 116));
        LinearLayout.LayoutParams captionParams = matchWrap();
        captionParams.topMargin = dp(14);
        root.addView(caption, captionParams);

        EditText input = new EditText(this);
        input.setHint(hint);
        input.setTextSize(16);
        input.setInputType(inputType);
        input.setSingleLine(true);
        root.addView(input, matchWrap());
        return input;
    }

    private View divider() {
        View line = new View(this);
        line.setBackgroundColor(Color.rgb(220, 229, 229));
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
        params.topMargin = dp(20);
        params.bottomMargin = dp(16);
        line.setLayoutParams(params);
        return line;
    }

    private Button button(String text) {
        Button button = new Button(this);
        button.setText(text);
        button.setAllCaps(false);
        return button;
    }

    private LinearLayout.LayoutParams matchWrap() {
        return new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    private void fillForm() {
        serverInput.setText(config.baseUrl());
        tokenInput.setText(config.token());
        slotInput.setText(String.valueOf(config.subscriptionId()));
        pollInput.setText(String.valueOf(config.pollSeconds()));
    }

    private void saveConfig() {
        String url = serverInput.getText().toString().trim();
        String token = tokenInput.getText().toString().trim();
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            toast("服务器地址需以 http:// 或 https:// 开头");
            return;
        }
        int subscriptionId = parseInt(slotInput.getText().toString(), -1);
        int pollSeconds = parseInt(pollInput.getText().toString(), GatewayConfig.DEFAULT_POLL_SECONDS);
        config.setBaseUrl(url);
        config.setToken(token);
        config.setSubscriptionId(subscriptionId);
        config.setPollSeconds(pollSeconds);
        fillForm();
        toast("配置已保存");
        refreshStatus();
    }

    private void startGateway() {
        if (!config.isConfigured()) {
            toast("请先保存服务器地址和网关令牌");
            return;
        }
        if (!hasSmsPermission()) {
            requestNeededPermissions();
            toast("请先允许发送短信权限");
            return;
        }
        GatewayService.start(this);
        toast("网关启动中");
        statusView.postDelayed(this::refreshStatus, 800);
    }

    private void stopGateway() {
        GatewayService.stop(this);
        toast("网关已停止");
        statusView.postDelayed(this::refreshStatus, 500);
    }

    private void sendTest() {
        if (!hasSmsPermission()) {
            requestNeededPermissions();
            return;
        }
        String phone = testPhoneInput.getText().toString().trim();
        if (phone.isEmpty()) {
            toast("请输入测试号码");
            return;
        }
        SmsTransport transport = new AndroidSmsTransport(this);
        new Thread(() -> {
            SmsTransport.Result result = transport.send(phone, "【潘多拉】合同到期通知通道测试，无需回复。");
            GatewayLog.append(this, "测试发送：" + result.detail);
            runOnUiThread(() -> { refreshLog(); toast(result.detail); });
        }).start();
    }

    private void refreshStatus() {
        String state = GatewayService.isRunning() ? "运行中"
                : (config.enabled() ? "已启用，等待启动" : "未启动");
        String server = config.baseUrl().isEmpty() ? "未配置" : config.baseUrl();
        statusView.setText("状态：" + state + "\n服务器：" + server
                + "\n轮询间隔：" + config.pollSeconds() + " 秒");
    }

    private void refreshLog() {
        String text = GatewayLog.read(this);
        logView.setText(text == null || text.trim().isEmpty() ? "暂无日志" : text.trim());
    }

    private void requestIgnoreBatteryOptimizations() {
        PowerManager power = (PowerManager) getSystemService(POWER_SERVICE);
        if (power != null && power.isIgnoringBatteryOptimizations(getPackageName())) {
            toast("已在电池优化白名单中");
            return;
        }
        try {
            Intent intent = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            intent.setData(Uri.parse("package:" + getPackageName()));
            startActivity(intent);
        } catch (Exception unsupported) {
            try {
                startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
            } catch (Exception ignored) {
                toast("请在系统设置中手动允许后台运行");
            }
        }
    }

    private boolean hasSmsPermission() {
        return checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED;
    }

    private void requestNeededPermissions() {
        List<String> missing = new ArrayList<>();
        if (!hasSmsPermission()) missing.add(Manifest.permission.SEND_SMS);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
                && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            missing.add(Manifest.permission.POST_NOTIFICATIONS);
        }
        if (missing.isEmpty()) return;
        requestPermissions(missing.toArray(new String[0]), REQUEST_PERMISSIONS);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode != REQUEST_PERMISSIONS) return;
        if (!hasSmsPermission()) toast("没有短信权限，网关无法发送");
    }

    private int parseInt(String value, int fallback) {
        try {
            return Integer.parseInt(value.trim());
        } catch (Exception invalid) {
            return fallback;
        }
    }

    private void toast(String message) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
