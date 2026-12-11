package cn.pandora.employee.flutter.push

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.SystemClock

/**
 * allow-while-idle 闹钟：即使进程在 Doze 中被回收，也能把推送服务重新拉活。
 * 服务每次复活后重新排程，退出登录时取消；划掉应用仍保留，只有用户强停才会失效。
 */
internal object PushAlarm {
    const val ACTION = "cn.pandora.employee.flutter.push.TICK"
    const val INTERVAL_MS = 15 * 60 * 1000L

    fun schedule(context: Context) = schedule(context, INTERVAL_MS)

    fun schedule(context: Context, delayMs: Long) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            manager.setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + delayMs,
                pending(context),
            )
        } catch (_: Exception) {
        }
    }

    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        manager.cancel(pending(context))
    }

    private fun pending(context: Context): PendingIntent {
        val intent = Intent(context, PushAlarmReceiver::class.java).setAction(ACTION)
        return PendingIntent.getBroadcast(
            context,
            4401,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
