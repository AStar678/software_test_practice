package cn.pandora.employee.flutter.push

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import cn.pandora.employee.flutter.MainActivity
import cn.pandora.employee.flutter.R

/** 两条通道：静默的推送常驻横幅，以及可见的消息通知。 */
internal object PushNotify {
    const val CHANNEL_MESSAGE = "pandora_employee_push_message"
    const val CHANNEL_SERVICE = "pandora_employee_push_service"

    /** 系统 id 从该基数递增；notificationId -> systemId 的映射由服务持有。 */
    private var nextId = 4300

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val message = NotificationChannel(
            CHANNEL_MESSAGE,
            "潘多拉消息推送",
            NotificationManager.IMPORTANCE_HIGH,
        )
        message.description = "任务审核、结果、提醒等新通知的横幅提醒"
        manager.createNotificationChannel(message)
        val service = NotificationChannel(
            CHANNEL_SERVICE,
            "推送连接",
            NotificationManager.IMPORTANCE_LOW,
        )
        service.description = "保持推送长连接在后台运行"
        service.setShowBadge(false)
        manager.createNotificationChannel(service)
    }

    fun canPost(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        if (!manager.areNotificationsEnabled()) return false
        val channel = manager.getNotificationChannel(CHANNEL_MESSAGE)
        return channel == null || channel.importance != NotificationManager.IMPORTANCE_NONE
    }

    /**
     * 显示一条推送通知。点击始终打开应用自己的通知列表，由列表重新向服务端取权威内容。
     */
    @Synchronized
    fun showMessage(context: Context, event: PushEvent): Int {
        val id = nextId++
        val manager = context.getSystemService(NotificationManager::class.java)
            ?: throw IllegalStateException("系统通知服务不可用")
        val open = Intent(context, MainActivity::class.java)
            .putExtra(MainActivity.EXTRA_OPEN_NOTIFICATIONS, true)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
        val pending = PendingIntent.getActivity(
            context,
            id,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(context, CHANNEL_MESSAGE)
            .setContentTitle(event.displayTitle)
            .setContentText(event.displayBody)
            .setStyle(Notification.BigTextStyle().bigText(event.displayBody))
            .setSmallIcon(R.drawable.ic_stat_pandora)
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setWhen(if (event.at > 0) event.at else System.currentTimeMillis())
            .setShowWhen(true)
        if (event.urgent) {
            wakeScreen(context)
            builder.setCategory(Notification.CATEGORY_ALARM)
                .setPriority(Notification.PRIORITY_MAX)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        manager.notify(id, builder.build())
        return id
    }

    /** 服务端在撤回窗口内撤下事件时，同步撤掉已经显示的横幅。 */
    fun cancel(context: Context, systemId: Int) {
        context.getSystemService(NotificationManager::class.java)?.cancel(systemId)
    }

    /** 截止类提醒短暂点亮屏幕；失败不重试。 */
    private fun wakeScreen(context: Context) {
        try {
            val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            if (power.isInteractive) return
            @Suppress("DEPRECATION")
            val lock = power.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                "pandora:employee-push-wake",
            )
            lock.acquire(8_000L)
        } catch (_: Exception) {
        }
    }

    fun serviceNotification(context: Context, text: String): Notification {
        val open = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val pending = PendingIntent.getActivity(
            context,
            0,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(context, CHANNEL_SERVICE)
            .setContentTitle("潘多拉推送运行中")
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_pandora)
            .setContentIntent(pending)
            .setOngoing(true)
            .build()
    }
}
