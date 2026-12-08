package cn.pandora.push;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.SystemClock;

/**
 * Wakes the client even when the process was killed: AlarmManager's allow-while-idle alarm
 * fires in Doze, and the system keeps it across a swipe-away (but not a force-stop).
 */
public final class PushAlarm {
    static final String ACTION = "cn.pandora.push.action.TICK";
    static final long INTERVAL_MS = 15 * 60 * 1000L;

    private PushAlarm() {
    }

    public static void schedule(Context context) {
        schedule(context, INTERVAL_MS);
    }

    public static void schedule(Context context, long delayMs) {
        AlarmManager manager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (manager == null) return;
        PendingIntent pending = pending(context);
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                manager.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        SystemClock.elapsedRealtime() + delayMs, pending);
            } else {
                manager.set(AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        SystemClock.elapsedRealtime() + delayMs, pending);
            }
        } catch (Exception ignored) {
        }
    }

    public static void cancel(Context context) {
        AlarmManager manager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (manager == null) return;
        manager.cancel(pending(context));
    }

    private static PendingIntent pending(Context context) {
        Intent intent = new Intent(context, AlarmReceiver.class).setAction(ACTION);
        return PendingIntent.getBroadcast(context, 4401, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
