package cn.pandora.push;

import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Keeps one SSE connection alive in the foreground and turns every incoming event into a
 * notification. No business rule lives here: the server decides what is worth pushing.
 *
 * Two safety nets sit behind it: every (re)connect first catches up on missed messages, and a
 * 15-minute allow-while-idle alarm revives the whole thing after the process gets killed.
 */
public final class PushService extends Service {
    public static final String ACTION_START = "cn.pandora.push.action.START";
    public static final String ACTION_STOP = "cn.pandora.push.action.STOP";

    private static final int SERVICE_NOTIFICATION_ID = 4201;
    private static volatile boolean alive;
    private static volatile String state = "未启动";
    private static volatile String lastError = "";

    private ExecutorService executor;
    private volatile boolean running;
    private PushConfig config;
    private SseClient client;

    public static boolean isRunning() {
        return alive;
    }

    public static String state() {
        return state;
    }

    public static String lastError() {
        return lastError;
    }

    public static void start(Context context) {
        Intent intent = new Intent(context, PushService.class).setAction(ACTION_START);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent);
        } else {
            context.startService(intent);
        }
    }

    public static void stop(Context context) {
        context.startService(new Intent(context, PushService.class).setAction(ACTION_STOP));
    }

    @Override
    public void onCreate() {
        super.onCreate();
        alive = true;
        state = "已启动";
        config = new PushConfig(this);
        Notifier.ensureChannels(this);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? ACTION_START : intent.getAction();
        if (ACTION_STOP.equals(action)) {
            if (config != null) config.setEnabled(false);
            PushAlarm.cancel(this);
            running = false;
            SseClient current = client;
            if (current != null) current.stop();
            stopSelf();
            return START_NOT_STICKY;
        }
        if (config == null) config = new PushConfig(this);
        if (!config.isConfigured()) {
            // startForegroundService() must reach startForeground() quickly, even when we
            // immediately give up, otherwise the system kills us with a timeout.
            startInForeground("未配置服务器地址");
            PushLog.append(this, "未配置服务器地址，推送未启动");
            state = "未配置";
            stopSelf();
            return START_NOT_STICKY;
        }
        startInForeground("正在连接 " + config.baseUrl());
        PushAlarm.schedule(this);
        if (!running) {
            running = true;
            config.setEnabled(true);
            executor = Executors.newSingleThreadExecutor();
            executor.execute(this::loop);
        }
        return START_STICKY;
    }

    private void loop() {
        int[] attempts = {0};
        while (running) {
            // Catch up before connecting: after a reboot or a long sleep this is what makes the
            // missed messages appear even if the stream never comes up.
            PushCatchUp.run(this, config);
            if (!running) break;

            state = "连接中";
            updateBanner("正在连接 " + config.baseUrl());
            SseClient current = new SseClient();
            client = current;
            current.run(config.baseUrl(), config.device(), config.token(), config.lastSeq(),
                    new SseClient.Listener() {
                        @Override
                        public void onConnected() {
                            attempts[0] = 0;
                            state = "已连接";
                            lastError = "";
                            PushLog.append(PushService.this, "已连接服务器，等待推送");
                            updateBanner("已连接，等待推送");
                        }

                        @Override
                        public void onMessage(PushEvent event) {
                            deliver(event);
                        }

                        @Override
                        public void onDisconnected(String reason) {
                            lastError = reason;
                            state = running ? "重连中" : "已停止";
                            PushLog.append(PushService.this, "连接断开：" + reason);
                        }
                    });
            client = null;
            if (!running) break;

            attempts[0]++;
            int delay = backoffSeconds(attempts[0]);
            state = "重连中";
            updateBanner(delay + " 秒后重连（" + lastError + "）");
            sleepInterruptibly(delay);
        }
    }

    private void deliver(PushEvent event) {
        boolean shown = Notifier.showMessage(this, event);
        if (event.seq > config.lastSeq()) config.setLastSeq(event.seq);
        PushLog.append(this, "收到推送 #" + event.seq + "：" + event.title
                + (shown ? "" : "（通知权限未开启）"));
    }

    private static int backoffSeconds(int attempt) {
        if (attempt <= 0) return 3;
        int value = 3 << Math.min(attempt - 1, 5); // 3,6,12,24,48,96
        return Math.min(value, 60);
    }

    private void sleepInterruptibly(int seconds) {
        long remaining = seconds * 1000L;
        while (running && remaining > 0) {
            long slice = Math.min(500L, remaining);
            try {
                Thread.sleep(slice);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                return;
            }
            remaining -= slice;
        }
    }

    private void startInForeground(String text) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(SERVICE_NOTIFICATION_ID, Notifier.serviceNotification(this, text),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
        } else {
            startForeground(SERVICE_NOTIFICATION_ID, Notifier.serviceNotification(this, text));
        }
    }

    private void updateBanner(String text) {
        try {
            android.app.NotificationManager manager = getSystemService(android.app.NotificationManager.class);
            if (manager != null) manager.notify(SERVICE_NOTIFICATION_ID, Notifier.serviceNotification(this, text));
        } catch (Exception ignored) {
        }
    }

    @Override
    public void onTaskRemoved(Intent rootIntent) {
        if (running) {
            PushLog.append(this, "任务被划掉，安排自动恢复");
            PushAlarm.schedule(this, 2000);
        }
        super.onTaskRemoved(rootIntent);
    }

    @Override
    public void onDestroy() {
        running = false;
        SseClient current = client;
        if (current != null) current.stop();
        if (executor != null) executor.shutdownNow();
        alive = false;
        state = "已停止";
        PushLog.append(this, "推送服务已停止");
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
