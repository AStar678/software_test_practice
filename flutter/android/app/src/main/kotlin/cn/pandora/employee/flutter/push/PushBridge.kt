package cn.pandora.employee.flutter.push

import android.content.Context
import cn.pandora.employee.flutter.MainActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter 与原生推送之间的唯一通道：状态查询、权限申请、启停控制、会话同步与
 * 通知点击事件都在这里收口。所有方法都在主线程调用。
 */
internal object PushBridge {
    const val CHANNEL = "cn.pandora.employee.flutter/push"

    fun attach(activity: MainActivity, engine: FlutterEngine): MethodChannel {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
            try {
                handle(activity, call, result)
            } catch (error: Exception) {
                result.error(
                    "push_error",
                    error.message ?: error.javaClass.simpleName,
                    null,
                )
            }
        }
        return channel
    }

    private fun handle(
        activity: MainActivity,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "status" -> result.success(status(activity))
            "start" -> {
                PushPrefs(activity).enabled = true
                PushService.start(activity)
                result.success(status(activity))
            }
            "stop" -> {
                PushPrefs(activity).enabled = false
                PushService.stop(activity)
                result.success(status(activity))
            }
            "restart" -> {
                PushPrefs(activity).enabled = true
                PushService.restart(activity)
                result.success(status(activity))
            }
            "requestNotificationPermission" ->
                activity.requestPostNotifications { granted -> result.success(granted) }
            "syncSession" -> {
                val origin = call.argument<String>("origin")
                val token = call.argument<String>("token")
                val start = call.argument<Boolean>("start") ?: true
                if (origin.isNullOrBlank() || token.isNullOrBlank()) {
                    result.error("invalid_session", "缺少推送会话参数", null)
                    return
                }
                val store = SessionStore(activity)
                val changed = store.restoreOrigin() != origin || store.restore() != token
                if (!store.save(origin, token)) {
                    result.error("session_store_failed", "无法安全保存推送会话", null)
                    return
                }
                if (start && PushPrefs(activity).enabled && PushService.isRunning()) {
                    // 会话轮换后必须换一条新流，旧流的鉴权会在下一次心跳被服务端拒绝。
                    if (changed) PushService.restart(activity)
                } else if (start && PushPrefs(activity).enabled) {
                    PushService.start(activity)
                }
                result.success(status(activity))
            }
            "clearSession" -> {
                SessionStore(activity).forget()
                PushService.stop(activity)
                PushAlarm.cancel(activity)
                // 暂停属于当前登录；下次登录默认恢复推送。
                PushPrefs(activity).enabled = true
                result.success(status(activity))
            }
            "consumeOpenRequest" -> result.success(activity.consumePendingOpen())
            else -> result.notImplemented()
        }
    }

    private fun status(context: Context): Map<String, Any> = mapOf(
        "supported" to true,
        "running" to PushService.isRunning(),
        "state" to if (PushPrefs(context).enabled) PushService.state() else "已暂停",
        "error" to PushService.lastError(),
        "allowed" to PushNotify.canPost(context),
    )
}
