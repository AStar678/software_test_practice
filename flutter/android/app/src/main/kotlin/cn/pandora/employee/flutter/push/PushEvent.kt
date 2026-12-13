package cn.pandora.employee.flutter.push

import org.json.JSONException
import org.json.JSONObject

/**
 * 服务端推送流的一帧：一条已投递通知，或一次事件撤回。
 *
 * 字段与服务端 PushHub 的 wire payload 一一对应；撤回帧只携带被撤回的通知 id，
 * 用于把已经出现在通知栏的横幅一并撤掉。
 */
internal class PushEvent(
    val type: String,
    val id: String?,
    val title: String?,
    val summary: String?,
    val purpose: String?,
    val category: String?,
    val taskId: String?,
    val revoked: Boolean,
    val sync: Boolean,
    val at: Long,
    val revokedIds: List<String>,
) {
    /** 通知标签与应用内列表一致：需我审核/结果告知/提醒/评论/工作通知。 */
    val label: String
        get() = when (category ?: "other") {
            "review" -> "需我审核"
            "result" -> "结果告知"
            "reminder" -> "提醒"
            "comment" -> "评论"
            else -> "工作通知"
        }

    val displayTitle: String
        get() = title?.takeIf { it.isNotEmpty() }
            ?: purpose?.takeIf { it.isNotEmpty() }
            ?: "潘多拉新通知"

    val displayBody: String
        get() {
            val prefix = "$label："
            val text = summary?.takeIf { it.isNotEmpty() }
            return if (text == null) "${prefix}请打开潘多拉查看详情。" else prefix + text
        }

    /** 截止类提醒是唯一允许点亮屏幕的通知类别。 */
    val urgent: Boolean
        get() = category == "reminder"

    companion object {
        fun parse(json: String?): PushEvent? {
            if (json.isNullOrBlank()) return null
            return try {
                val data = JSONObject(json)
                val type = data.optString("type", "notification")
                if (type == "revoked") {
                    val ids = mutableListOf<String>()
                    data.optJSONArray("ids")?.let { array ->
                        for (index in 0 until array.length()) {
                            val value = array.optString(index)
                            if (value.isNotEmpty()) ids.add(value)
                        }
                    }
                    PushEvent(
                        type = type,
                        id = null,
                        title = null,
                        summary = null,
                        purpose = null,
                        category = null,
                        taskId = null,
                        revoked = true,
                        sync = false,
                        at = data.optLong("at", System.currentTimeMillis()),
                        revokedIds = ids,
                    )
                } else {
                    PushEvent(
                        type = "notification",
                        id = data.nullableString("id"),
                        title = data.nullableString("title"),
                        summary = data.nullableString("summary"),
                        purpose = data.nullableString("purpose"),
                        category = data.nullableString("category"),
                        taskId = data.nullableString("taskId"),
                        revoked = data.optBoolean("revoked"),
                        sync = data.optBoolean("sync"),
                        at = data.optLong("at", System.currentTimeMillis()),
                        revokedIds = emptyList(),
                    )
                }
            } catch (_: JSONException) {
                null
            }
        }

        // #72 会按当前权限隐藏标题、任务标识；JSON null 不能变成通知栏里的 "null" 文本。
        private fun JSONObject.nullableString(name: String): String? =
            if (isNull(name)) null else optString(name)
    }
}
