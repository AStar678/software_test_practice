package cn.pandora.employee.flutter.push

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONException

/**
 * 推送客户端的本地小记忆：哪些通知 id 已经在本机响过。
 *
 * 这里没有任何凭证，只存去重 id；重连或闹钟拉活时服务端会重放未读 backlog，
 * 靠这份去重表避免同一条消息响两次。
 */
internal class PushPrefs(context: Context) {
    private val prefs: SharedPreferences =
        context.getSharedPreferences("pandora_push", Context.MODE_PRIVATE)

    // 暂停必须跨进程、手机重启保留，避免兜底闹钟或开机广播重新拉起服务。
    var enabled: Boolean
        get() = prefs.getBoolean("enabled", true)
        set(value) { prefs.edit().putBoolean("enabled", value).commit() }

    fun seen(id: String): Boolean = ids().contains(id)

    fun markSeen(id: String) {
        val ids = ids()
        if (!ids.add(id)) return
        while (ids.size > CAP) ids.remove(ids.iterator().next())
        val array = JSONArray()
        for (value in ids) array.put(value)
        prefs.edit().putString("seen", array.toString()).apply()
    }

    private fun ids(): LinkedHashSet<String> {
        val ids = LinkedHashSet<String>()
        try {
            val array = JSONArray(prefs.getString("seen", "[]"))
            for (index in 0 until array.length()) {
                val value = array.optString(index)
                if (value.isNotEmpty()) ids.add(value)
            }
        } catch (_: JSONException) {
            // 损坏即当作空表，下一次连接会重新补发未读。
        }
        return ids
    }

    private companion object {
        /** 未读副本会在服务端过期，本地只需保留一个小窗口。 */
        const val CAP = 300
    }
}
