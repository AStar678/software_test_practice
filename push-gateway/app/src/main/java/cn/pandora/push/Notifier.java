package cn.pandora.push;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;

/** Owns both notification channels: the persistent service banner and the actual pushes. */
public final class Notifier {
    public static final String CHANNEL_MESSAGE = "pandora_push_message";
    public static final String CHANNEL_SERVICE = "pandora_push_service";

    private static int nextId = 4300;

    private Notifier() {
    }

    public static void ensureChannels(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) return;

        NotificationChannel message = new NotificationChannel(
                CHANNEL_MESSAGE, "潘多拉消息推送", NotificationManager.IMPORTANCE_HIGH);
        message.setDescription("管理端下发的通知消息");
        manager.createNotificationChannel(message);

        NotificationChannel service = new NotificationChannel(
                CHANNEL_SERVICE, "推送连接", NotificationManager.IMPORTANCE_LOW);
        service.setDescription("保持推送长连接在后台运行");
        manager.createNotificationChannel(service);
    }

    public static boolean canPost(Context context) {
        if (Build.VERSION.SDK_INT >= 33) {
            return context.checkSelfPermission("android.permission.POST_NOTIFICATIONS")
                    == PackageManager.PERMISSION_GRANTED;
        }
        return true;
    }

    /** Shows one pushed message. Returns false when the user has not granted notifications. */
    public static boolean showMessage(Context context, PushEvent event) {
        if (!canPost(context)) return false;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) return false;

        Intent open = new Intent(context, MainActivity.class)
                .putExtra("pushed_title", event.title)
                .putExtra("pushed_body", event.body)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent pending = PendingIntent.getActivity(context, nextId, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

        Notification.Builder builder = new Notification.Builder(context, CHANNEL_MESSAGE)
                .setContentTitle(event.title)
                .setContentText(event.body)
                .setStyle(new Notification.BigTextStyle().bigText(event.body == null ? "" : event.body))
                .setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentIntent(pending)
                .setAutoCancel(true)
                .setWhen(System.currentTimeMillis())
                .setShowWhen(true);
        if (isUrgent(event)) {
            // A locked screen does not turn itself on for a normal notification on most Chinese
            // ROMs, so an urgent message wakes the panel explicitly and can take over the lock
            // screen through a full-screen intent.
            wakeScreen(context);
            builder.setCategory(Notification.CATEGORY_ALARM)
                    .setFullScreenIntent(pending, true)
                    .setPriority(Notification.PRIORITY_MAX)
                    .setDefaults(Notification.DEFAULT_ALL);
        }
        manager.notify(nextId++, builder.build());
        return true;
    }

    public static boolean isUrgent(PushEvent event) {
        return "high".equalsIgnoreCase(event.level) || "urgent".equalsIgnoreCase(event.level);
    }

    /** Turns the panel on for a few seconds; the flag is what actually lights the screen. */
    private static void wakeScreen(Context context) {
        try {
            android.os.PowerManager power =
                    (android.os.PowerManager) context.getSystemService(Context.POWER_SERVICE);
            if (power == null) return;
            android.os.PowerManager.WakeLock lock = power.newWakeLock(
                    android.os.PowerManager.SCREEN_BRIGHT_WAKE_LOCK
                            | android.os.PowerManager.ACQUIRE_CAUSES_WAKEUP
                            | android.os.PowerManager.ON_AFTER_RELEASE,
                    "pandora:push-wake");
            lock.acquire(8000L);
        } catch (Exception ignored) {
        }
    }

    public static Notification serviceNotification(Context context, String text) {
        Intent open = new Intent(context, MainActivity.class);
        PendingIntent pending = PendingIntent.getActivity(context, 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(context, CHANNEL_SERVICE)
                .setContentTitle("潘多拉推送运行中")
                .setContentText(text)
                .setSmallIcon(android.R.drawable.ic_popup_sync)
                .setContentIntent(pending)
                .setOngoing(true)
                .build();
    }
}
