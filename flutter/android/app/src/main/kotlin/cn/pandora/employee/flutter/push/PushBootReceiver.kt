package cn.pandora.employee.flutter.push

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper

/**
 * 重启后恢复推送流：会话材料由 Keystore 保护的本地存储恢复，无需用户再次登录。
 * 默认禁止自启动的设备上，首次手动打开应用会重新排好这一切。
 */
class PushBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val app = context.applicationContext
        // goAsync 让广播进程在延迟期间保持存活；开机早期直接抢占会与系统启动服务冲突。
        val pending = goAsync()
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                if (PushPrefs(app).enabled && !PushService.isRunning() &&
                    SessionStore(app).restore().isNotEmpty()) {
                    PushService.start(app)
                }
            } finally {
                pending.finish()
            }
        }, 5_000L)
    }
}
