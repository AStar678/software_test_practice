package cn.pandora.employee.flutter.push

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * 用一条常驻的、带鉴权的 SSE 长连接把服务端通知变成系统通知，不依赖任何第三方推送 SDK。
 *
 * 连接复用与应用界面相同的 Bearer 会话。断线后指数退避重连；每次（重）连服务端都会重放
 * 未读 backlog，本机按通知 id 去重，因此离线期间到达的消息仍会补到通知栏。15 分钟的
 * allow-while-idle 闹钟在进程被回收后拉活整个服务；退出登录后服务与闹钟一并停止。
 */
class PushService : Service() {
    private var executor: ExecutorService? = null

    @Volatile
    private var running = false

    private var client: PushClient? = null
    private var dedup: PushPrefs? = null
    private var sessions: SessionStore? = null

    override fun onCreate() {
        super.onCreate()
        alive = true
        PushNotify.ensureChannels(this)
        dedup = PushPrefs(this)
        sessions = SessionStore(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START
        if (action == ACTION_STOP || !PushPrefs(this).enabled) {
            stateText = "已停止"
            lastError = ""
            PushAlarm.cancel(this)
            running = false
            client?.stop()
            stopSelf()
            return START_NOT_STICKY
        }
        if (action == ACTION_RESTART && running && executor != null) {
            // 服务已在运行：先续上前台契约，再断开当前流，让循环重连并补发未读 backlog。
            startInForeground("正在重连推送")
            client?.stop()
            return START_STICKY
        }
        // startForegroundService() 必须尽快抵达 startForeground()，否则系统会按超时杀掉进程。
        startInForeground("正在启动推送")
        val token = sessions?.restore().orEmpty()
        if (token.isEmpty()) {
            stateText = "未登录"
            updateBanner("尚未登录，推送待命")
            stopSelf()
            return START_NOT_STICKY
        }
        if (sessions?.restoreOrigin().isNullOrEmpty()) {
            stateText = "推送未配置"
            lastError = "请打开潘多拉重新登录以启用推送。"
            updateBanner("推送未配置")
            stopSelf()
            return START_NOT_STICKY
        }
        PushAlarm.schedule(this)
        if (!running) {
            running = true
            val worker = Executors.newSingleThreadExecutor()
            executor = worker
            worker.execute { loop() }
        }
        return START_STICKY
    }

    private fun loop() {
        var attempt = 0L
        while (running) {
            // 每轮都重读 token：界面重新登录必须能切换流，退出登录会清空存储并在此结束。
            val token = sessions?.restore().orEmpty()
            if (token.isEmpty()) {
                stateText = "未登录"
                updateBanner("尚未登录，推送待命")
                running = false
                PushAlarm.cancel(this)
                stopSelf()
                return
            }
            val origin = sessions?.restoreOrigin().orEmpty()
            if (origin.isEmpty()) {
                stateText = "推送未配置"
                lastError = "请打开潘多拉重新登录以启用推送。"
                updateBanner("推送未配置")
                running = false
                stopSelf()
                return
            }
            stateText = "连接中"
            updateBanner("正在连接服务器")
            val current = PushClient()
            client = current
            val failures = attempt
            current.run(
                origin,
                token,
                object : PushClient.Listener {
                    override fun onConnected() {
                        stateText = "已连接"
                        lastError = ""
                        updateBanner("已连接，正在等待新通知")
                    }

                    override fun onMessage(event: PushEvent) {
                        handle(event)
                    }

                    override fun onDisconnected(reason: String, httpStatus: Int) {
                        if (httpStatus == 401) {
                            stateText = "登录已过期"
                            lastError = "登录已过期，请打开潘多拉重新登录。"
                            updateBanner("登录已过期")
                        } else if (reason != "已停止") {
                            lastError = reason
                        }
                    }
                },
            )
            client = null
            if (!running) break
            if (stateText == "登录已过期") {
                PushAlarm.cancel(this)
                running = false
                stopSelf()
                return
            }
            attempt = if (stateText == "已连接") 0 else failures + 1
            stateText = "重连中"
            val delay = minOf(RETRY_CAP_MS, RETRY_BASE_MS shl minOf(attempt, 6L).toInt())
            updateBanner("连接断开，${delay / 1000} 秒后重试")
            if (!sleep(delay)) break
        }
    }

    private fun handle(event: PushEvent) {
        if (event.type == "revoked") {
            for (id in event.revokedIds) {
                posted.remove(id)?.let { PushNotify.cancel(this, it) }
            }
            return
        }
        val id = event.id
        if (event.revoked || id.isNullOrEmpty()) return // 到达前已被撤回
        if (dedup?.seen(id) == true) return
        if (!PushNotify.canPost(this)) {
            // 不标记已读：授权前到达的帧必须在下次（重）连重放，授权后仍能进通知栏。
            lastError = "通知权限未开启，新通知只在应用内显示。"
            return
        }
        try {
            val systemId = PushNotify.showMessage(this, event)
            // 只在真正写入通知栏后去重；权限在检查与发送之间被撤销时仍可重放。
            dedup?.markSeen(id)
            posted[id] = systemId
        } catch (_: Exception) {
            lastError = "无法显示系统通知，新通知只在应用内显示。"
        }
    }

    private fun sleep(millis: Long): Boolean {
        return try {
            Thread.sleep(millis)
            running
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            false
        }
    }

    private fun startInForeground(text: String) {
        val banner: Notification = PushNotify.serviceNotification(this, text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                SERVICE_NOTIFICATION_ID,
                banner,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(SERVICE_NOTIFICATION_ID, banner)
        }
    }

    private fun updateBanner(text: String) {
        try {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            manager.notify(SERVICE_NOTIFICATION_ID, PushNotify.serviceNotification(this, text))
        } catch (_: Exception) {
            // 通知权限被撤销或通道被系统调整时，连接仍应继续，状态仍可由设置页读取。
        }
    }

    override fun onDestroy() {
        alive = false
        running = false
        client?.stop()
        executor?.shutdownNow()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val ACTION_START = "cn.pandora.employee.flutter.push.START"
        const val ACTION_STOP = "cn.pandora.employee.flutter.push.STOP"
        const val ACTION_RESTART = "cn.pandora.employee.flutter.push.RESTART"

        private const val SERVICE_NOTIFICATION_ID = 4201
        private const val RETRY_BASE_MS = 5_000L
        private const val RETRY_CAP_MS = 300_000L

        @Volatile
        private var alive = false

        @Volatile
        private var stateText = "未启动"

        @Volatile
        private var lastError = ""

        /** notificationId -> 已显示的系统通知 id，用于撤回时撤销横幅。 */
        private val posted = ConcurrentHashMap<String, Int>()

        fun isRunning(): Boolean = alive

        fun state(): String = stateText

        fun lastError(): String = lastError

        fun start(context: Context) {
            if (!PushPrefs(context).enabled) return
            val intent = Intent(context, PushService::class.java).setAction(ACTION_START)
            try {
                context.startForegroundService(intent)
            } catch (_: Exception) {
                // 后台启动受限：至少保留兜底闹钟，等下一次允许的时机再拉活。
                PushAlarm.schedule(context)
            }
        }

        fun stop(context: Context) {
            stateText = "已停止"
            lastError = ""
            PushAlarm.cancel(context)
            val wasRunning = alive
            alive = false
            if (!wasRunning) return
            val intent = Intent(context, PushService::class.java).setAction(ACTION_STOP)
            try {
                context.startService(intent)
            } catch (_: Exception) {
                context.stopService(Intent(context, PushService::class.java))
            }
        }

        /**
         * 断开当前连接并让循环重连，从而重放未读 backlog；不先停服务，避免与 stopSelf 竞态。
         * 服务未运行时等价于 [start]。
         */
        fun restart(context: Context) {
            if (!PushPrefs(context).enabled) return
            val intent = Intent(context, PushService::class.java).setAction(ACTION_RESTART)
            try {
                context.startForegroundService(intent)
            } catch (_: Exception) {
                start(context)
            }
        }
    }
}
