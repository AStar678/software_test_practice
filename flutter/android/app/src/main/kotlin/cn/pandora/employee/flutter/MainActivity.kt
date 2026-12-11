package cn.pandora.employee.flutter

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import cn.pandora.employee.flutter.push.PushBridge
import cn.pandora.employee.flutter.push.PushService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pushChannel: MethodChannel? = null
    private var pendingOpenNotifications = false
    private var permissionCallback: ((Boolean) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 从推送通知冷启动：记下意图，等 Dart 侧消费后打开通知中心。
        if (intent?.getBooleanExtra(EXTRA_OPEN_NOTIFICATIONS, false) == true) {
            pendingOpenNotifications = true
        }
        pushChannel = PushBridge.attach(this, flutterEngine)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pushChannel?.setMethodCallHandler(null)
        pushChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** 应用已在栈顶时点击通知，会走到这里。 */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (!intent.getBooleanExtra(EXTRA_OPEN_NOTIFICATIONS, false)) return
        val channel = pushChannel
        if (channel == null) {
            pendingOpenNotifications = true
        } else {
            channel.invokeMethod("openNotifications", null)
        }
    }

    internal fun consumePendingOpen(): Boolean {
        val value = pendingOpenNotifications
        pendingOpenNotifications = false
        // 消费后清掉启动意图，避免 Activity 重建时重复打开通知中心。
        intent?.removeExtra(EXTRA_OPEN_NOTIFICATIONS)
        return value
    }

    /** Android 13+ 需要运行时授权 POST_NOTIFICATIONS 才能显示系统推送。 */
    internal fun requestPostNotifications(callback: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            callback(true)
            return
        }
        permissionCallback = callback
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val callback = permissionCallback
        permissionCallback = null
        callback?.invoke(granted)
        if (granted) {
            // 授权前到达的帧没有去重，重连会重放未读 backlog，让它们进入通知栏。
            PushService.restart(this)
        }
    }

    companion object {
        const val EXTRA_OPEN_NOTIFICATIONS = "pushOpenNotifications"
        private const val PERMISSION_REQUEST = 9101
    }
}
