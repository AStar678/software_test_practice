package cn.pandora.smsgateway;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;

import java.util.List;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

/**
 * Long-running poller. It owns no business rule: the backend decides what may be sent, this
 * service only claims pending rows, hands them to an SmsTransport and reports the outcome.
 */
public final class GatewayService extends Service {
    public static final String ACTION_START = "cn.pandora.smsgateway.action.START";
    public static final String ACTION_STOP = "cn.pandora.smsgateway.action.STOP";

    private static final String CHANNEL_ID = "sms_gateway";
    private static final int NOTIFICATION_ID = 4101;
    private static volatile boolean alive;

    private ScheduledExecutorService executor;
    private volatile boolean running;
    private GatewayConfig config;
    private SmsTransport transport;

    public static boolean isRunning() {
        return alive;
    }

    public static void start(Context context) {
        Intent intent = new Intent(context, GatewayService.class).setAction(ACTION_START);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent);
        } else {
            context.startService(intent);
        }
    }

    public static void stop(Context context) {
        context.startService(new Intent(context, GatewayService.class).setAction(ACTION_STOP));
    }

    @Override
    public void onCreate() {
        super.onCreate();
        alive = true;
        config = new GatewayConfig(this);
        transport = new AndroidSmsTransport(this);
        createChannel();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? ACTION_START : intent.getAction();
        if (ACTION_STOP.equals(action)) {
            if (config != null) config.setEnabled(false);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (config == null) config = new GatewayConfig(this);
        if (transport == null) transport = new AndroidSmsTransport(this);
        if (!config.isConfigured()) {
            GatewayLog.append(this, "未配置服务器或令牌，网关未启动");
            stopSelf();
            return START_NOT_STICKY;
        }
        startInForeground();
        if (!running) {
            running = true;
            config.setEnabled(true);
            executor = Executors.newSingleThreadScheduledExecutor();
            executor.scheduleWithFixedDelay(this::pollSafely, 0, config.pollSeconds(), TimeUnit.SECONDS);
            GatewayLog.append(this, "网关已启动，每 " + config.pollSeconds() + " 秒拉取一次");
        }
        return START_STICKY;
    }

    private void startInForeground() {
        Intent open = new Intent(this, MainActivity.class);
        PendingIntent pending = PendingIntent.getActivity(this, 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification notification = new Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("短信网关运行中")
                .setContentText("等待管理端下发的短信任务")
                .setSmallIcon(android.R.drawable.ic_dialog_email)
                .setContentIntent(pending)
                .setOngoing(true)
                .build();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
        } else {
            startForeground(NOTIFICATION_ID, notification);
        }
    }

    private void createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager manager = getSystemService(NotificationManager.class);
        if (manager == null) return;
        NotificationChannel channel = new NotificationChannel(
                CHANNEL_ID, "短信网关", NotificationManager.IMPORTANCE_LOW);
        channel.setDescription("保持短信网关在后台运行");
        manager.createNotificationChannel(channel);
    }

    private void pollSafely() {
        if (!running) return;
        try {
            pollOnce();
        } catch (Exception error) {
            GatewayLog.append(this, "轮询失败：" + error.getMessage());
        }
    }

    private void pollOnce() throws Exception {
        GatewayApi api = new GatewayApi(config.baseUrl(), config.token());
        List<SmsTask> tasks = api.pending(5);
        for (SmsTask task : tasks) {
            if (!running) return;
            android.content.SharedPreferences receipts=getSharedPreferences("sms_receipts",MODE_PRIVATE);
            SmsTransport.Result result;
            if(receipts.contains(task.id+".ok")) {
                boolean ok=receipts.getBoolean(task.id+".ok",false);
                int code=receipts.getInt(task.id+".code",-100);
                String detail=receipts.getString(task.id+".detail","结果未知，请人工核查");
                result=ok?SmsTransport.Result.ok(code,detail):SmsTransport.Result.fail(code,detail);
            } else {
                receipts.edit().putBoolean(task.id+".ok",false).putInt(task.id+".code",-100)
                        .putString(task.id+".detail","发送中断，结果未知，请人工核查").commit();
                result=transport.send(task.phone,task.content);
                receipts.edit().putBoolean(task.id+".ok",result.ok).putInt(task.id+".code",result.code)
                        .putString(task.id+".detail",result.detail).commit();
            }
            GatewayLog.append(this, (result.ok ? "已发送 " : "发送失败 ")
                    + mask(task.phone) + "：" + result.detail);
            try {
                api.ack(task.id, result.ok, result.code, result.detail);
                if (!result.ok && result.code != -100) receipts.edit().remove(task.id+".ok")
                        .remove(task.id+".code").remove(task.id+".detail").commit();
            } catch (Exception ackError) {
                // After lease expiry, the persisted receipt is replayed without sending again.
                GatewayLog.append(this, "回执失败，等待服务端回收：" + ackError.getMessage());
            }
        }
    }

    private static String mask(String phone) {
        if (phone == null || phone.length() < 7) return "***";
        return phone.substring(0, 3) + "****" + phone.substring(phone.length() - 4);
    }

    @Override
    public void onDestroy() {
        running = false;
        alive = false;
        if (executor != null) executor.shutdownNow();
        GatewayLog.append(this, "网关已停止");
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
