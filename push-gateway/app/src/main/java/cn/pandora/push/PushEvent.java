package cn.pandora.push;

import org.json.JSONObject;

import java.util.UUID;

/** One pushed message as delivered by the server's SSE stream or the catch-up endpoint. */
public final class PushEvent {
    public final long seq;
    public final String id;
    public final String title;
    public final String body;
    public final String level;

    public PushEvent(long seq, String id, String title, String body, String level) {
        this.seq = seq;
        this.id = id;
        this.title = title;
        this.body = body;
        this.level = level;
    }

    public static PushEvent parse(String json) {
        if (json == null || json.trim().isEmpty()) return null;
        try {
            JSONObject payload = new JSONObject(json);
            String title = payload.optString("title", "").trim();
            if (title.isEmpty()) title = "潘多拉通知";
            String body = payload.optString("body", "");
            String id = payload.optString("id", "");
            if (id.isEmpty()) id = UUID.randomUUID().toString();
            String level = payload.optString("level", "normal");
            long seq = payload.optLong("seq", 0L);
            return new PushEvent(seq, id, title, body, level);
        } catch (Exception invalid) {
            return null;
        }
    }
}
