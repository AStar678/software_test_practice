package cn.pandora.push;

import android.content.Context;

/**
 * Shared catch-up step: show everything this device missed while it was offline, then move its
 * sequence cursor forward. Used both by the foreground service and by the 15-minute alarm, so it
 * works even when the system refuses to start a foreground service from the background.
 */
public final class PushCatchUp {
    private PushCatchUp() {
    }

    /** Returns how many messages were actually posted as notifications. */
    public static int run(Context context, PushConfig config) {
        if (!config.isConfigured()) return 0;
        try {
            long since = config.lastSeq();
            PushApi.Pending pending = PushApi.pending(
                    config.baseUrl(), config.device(), config.token(), since);

            if (since <= 0L) {
                // First run: do not replay the whole archive, just start from "now".
                config.setLastSeq(pending.lastSeq);
                PushLog.append(context, "首次同步，消息序号从 #" + pending.lastSeq + " 开始");
                return 0;
            }

            int posted = 0;
            for (PushEvent event : pending.items) {
                boolean shown = Notifier.showMessage(context, event);
                if (shown) posted++;
                if (event.seq > config.lastSeq()) config.setLastSeq(event.seq);
            }
            if (!pending.items.isEmpty()) {
                PushLog.append(context, "补收 " + pending.items.size() + " 条离线消息");
            }
            return posted;
        } catch (Exception error) {
            String detail = error.getMessage() == null
                    ? error.getClass().getSimpleName() : error.getMessage();
            PushLog.append(context, "补收失败：" + detail);
            return 0;
        }
    }
}
