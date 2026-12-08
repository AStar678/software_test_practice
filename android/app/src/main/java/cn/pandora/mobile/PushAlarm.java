package cn.pandora.mobile;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.SystemClock;

/**
 * Allow-while-idle alarm that revives the push service even after the process was reclaimed in
 * Doze. Rescheduled by the service after every revival, cancelled on logout; the device keeps it
 * across a swipe-away (but not a force-stop, which only the user can undo).
 */
final class PushAlarm {
  static final String ACTION = "cn.pandora.mobile.push.TICK";
  static final long INTERVAL_MS = 15 * 60 * 1000L;

  private PushAlarm() {}

  static void schedule(Context context) {
    schedule(context, INTERVAL_MS);
  }

  static void schedule(Context context, long delayMs) {
    AlarmManager manager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
    if (manager == null) return;
    try {
      manager.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP,
          SystemClock.elapsedRealtime() + delayMs, pending(context));
    } catch (Exception ignored) {
    }
  }

  static void cancel(Context context) {
    AlarmManager manager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
    if (manager != null) manager.cancel(pending(context));
  }

  private static PendingIntent pending(Context context) {
    Intent intent = new Intent(context, PushAlarmReceiver.class).setAction(ACTION);
    return PendingIntent.getBroadcast(context, 4401, intent,
        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
  }
}
