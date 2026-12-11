package cn.pandora.employee.flutter.push

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * AlarmManager 在设备空闲时触发。服务自己会重读会话，因此已退出登录的设备保持安静，
 * 也不会重新排程。
 */
class PushAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != PushAlarm.ACTION) return
        if (!PushPrefs(context).enabled || SessionStore(context).restore().isEmpty()) {
            PushAlarm.cancel(context)
            return
        }
        if (PushService.isRunning()) return
        PushService.start(context)
        PushAlarm.schedule(context)
    }
}
