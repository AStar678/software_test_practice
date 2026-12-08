package cn.pandora.mobile;

import java.util.ArrayList;
import java.util.List;
import org.json.*;

/** One frame of the server push stream: a delivered notification or an event withdrawal. */
final class PushEvent {
  /** "notification" for a new (or catch-up) message, "revoked" for a withdrawal. */
  final String type;
  final String id;
  final String title;
  final String summary;
  final String purpose;
  final String category;
  final String taskId;
  final boolean revoked;
  final boolean sync;
  final long at;
  /** Only set for type=revoked: the stored notification ids withdrawn with this event. */
  final List<String> revokedIds;

  private PushEvent(String type, String id, String title, String summary, String purpose,
      String category, String taskId, boolean revoked, boolean sync, long at, List<String> revokedIds) {
    this.type = type;
    this.id = id;
    this.title = title;
    this.summary = summary;
    this.purpose = purpose;
    this.category = category;
    this.taskId = taskId;
    this.revoked = revoked;
    this.sync = sync;
    this.at = at;
    this.revokedIds = revokedIds;
  }

  /** Notification labels mirror the in-app list: 审核/结果/提醒/评论/其他. */
  String label() {
    return switch (category == null ? "other" : category) {
      case "review" -> "需我审核";
      case "result" -> "结果告知";
      case "reminder" -> "提醒";
      case "comment" -> "评论";
      default -> "工作通知";
    };
  }

  String displayTitle() {
    if (title != null && !title.isEmpty()) return title;
    if (purpose != null && !purpose.isEmpty()) return purpose;
    return "潘多拉新通知";
  }

  String displayBody() {
    String prefix = label() + "：";
    return summary == null || summary.isEmpty() ? prefix + "请打开潘多拉查看详情。" : prefix + summary;
  }

  /** A deadline-style reminder is the only class allowed to wake the screen. */
  boolean urgent() {
    return "reminder".equals(category) && "提醒".equals(label());
  }

  static PushEvent parse(String json) {
    if (json == null || json.isBlank()) return null;
    try {
      JSONObject data = new JSONObject(json);
      String type = data.optString("type", "notification");
      if ("revoked".equals(type)) {
        List<String> ids = new ArrayList<>();
        JSONArray array = data.optJSONArray("ids");
        if (array != null) for (int i = 0; i < array.length(); i++) ids.add(array.optString(i));
        return new PushEvent(type, null, null, null, null, null, null, true, false,
            data.optLong("at", System.currentTimeMillis()), ids);
      }
      return new PushEvent("notification", data.optString("id"), data.optString("title"),
          data.optString("summary"), data.optString("purpose"), data.optString("category"),
          data.optString("taskId"), data.optBoolean("revoked"), data.optBoolean("sync"),
          data.optLong("at", System.currentTimeMillis()), null);
    } catch (JSONException invalid) {
      return null;
    }
  }
}
