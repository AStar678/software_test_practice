package cn.pandora.mobile;

import android.app.*;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.PowerManager;

/** Owns both channels: the silent service banner and the visible message notifications. */
final class PushNotify {
  static final String CHANNEL_MESSAGE = "pandora_push_message";
  static final String CHANNEL_SERVICE = "pandora_push_service";

  /** System ids grow from this base; notificationId -> systemId is kept by the service. */
  private static int nextId = 4300;

  private PushNotify() {}

  static void ensureChannels(Context context) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
    NotificationManager manager = context.getSystemService(NotificationManager.class);
    if (manager == null) return;
    NotificationChannel message = new NotificationChannel(
        CHANNEL_MESSAGE, "潘多拉消息推送", NotificationManager.IMPORTANCE_HIGH);
    message.setDescription("任务审核、结果、提醒等新通知的横幅提醒");
    manager.createNotificationChannel(message);
    NotificationChannel service = new NotificationChannel(
        CHANNEL_SERVICE, "推送连接", NotificationManager.IMPORTANCE_LOW);
    service.setDescription("保持推送长连接在后台运行");
    service.setShowBadge(false);
    manager.createNotificationChannel(service);
  }

  static boolean canPost(Context context) {
    if (Build.VERSION.SDK_INT >= 33)
      return context.checkSelfPermission("android.permission.POST_NOTIFICATIONS")
          == PackageManager.PERMISSION_GRANTED;
    return true;
  }

  /**
   * Shows one pushed notification. The tap always opens the app's own notification list, which
   * re-fetches from the server and therefore lands on the authoritative view of the message.
   */
  static int showMessage(Context context, PushEvent event) {
    int id = nextId++;
    NotificationManager manager = context.getSystemService(NotificationManager.class);
    if (manager == null) return id;
    Intent open = new Intent(context, MainActivity.class)
        .putExtra("pushOpenNotifications", true)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
    PendingIntent pending = PendingIntent.getActivity(context, id, open,
        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    Notification.Builder builder = new Notification.Builder(context, CHANNEL_MESSAGE)
        .setContentTitle(event.displayTitle())
        .setContentText(event.displayBody())
        .setStyle(new Notification.BigTextStyle().bigText(event.displayBody()))
        .setSmallIcon(R.drawable.ic_launcher_foreground)
        .setContentIntent(pending)
        .setAutoCancel(true)
        .setWhen(event.at > 0 ? event.at : System.currentTimeMillis())
        .setShowWhen(true);
    if (event.urgent()) {
      wakeScreen(context);
      builder.setCategory(Notification.CATEGORY_ALARM)
          .setPriority(Notification.PRIORITY_MAX)
          .setDefaults(Notification.DEFAULT_ALL);
    }
    manager.notify(id, builder.build());
    return id;
  }

  /** Cancels posted banners whose event was withdrawn on the server within its window. */
  static void cancel(Context context, int systemId) {
    NotificationManager manager = context.getSystemService(NotificationManager.class);
    if (manager != null) manager.cancel(systemId);
  }

  /** Lights the panel for a few seconds for deadline-class reminders; a no-op on failure. */
  private static void wakeScreen(Context context) {
    try {
      PowerManager power = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
      if (power == null || power.isInteractive()) return;
      PowerManager.WakeLock lock = power.newWakeLock(
          PowerManager.SCREEN_BRIGHT_WAKE_LOCK
              | PowerManager.ACQUIRE_CAUSES_WAKEUP
              | PowerManager.ON_AFTER_RELEASE,
          "pandora:push-wake");
      lock.acquire(8000L);
    } catch (Exception ignored) {
    }
  }

  static Notification serviceNotification(Context context, String text) {
    Intent open = new Intent(context, MainActivity.class)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    PendingIntent pending = PendingIntent.getActivity(context, 0, open,
        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    return new Notification.Builder(context, CHANNEL_SERVICE)
        .setContentTitle("潘多拉推送运行中")
        .setContentText(text)
        .setSmallIcon(R.drawable.ic_launcher_foreground)
        .setContentIntent(pending)
        .setOngoing(true)
        .build();
  }
}
