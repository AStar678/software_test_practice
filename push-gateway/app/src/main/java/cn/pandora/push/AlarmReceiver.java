package cn.pandora.push;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Fired every 15 minutes by AlarmManager. It pulls missed messages directly (a broadcast is
 * allowed to post notifications but must not always start a foreground service on Android 12+),
 * then tries to revive the long connection as a bonus.
 */
public final class AlarmReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        final Context app = context.getApplicationContext();
        PushConfig config = new PushConfig(app);
        if (!config.enabled() || !config.isConfigured()) {
            PushAlarm.cancel(app);
            return;
        }
        PushLog.append(app, "定时唤醒：检查离线消息");
        final PendingResult result = goAsync();
        new Thread(() -> {
            try {
                PushCatchUp.run(app, config);
            } finally {
                result.finish();
            }
        }, "push-alarm").start();

        try {
            PushService.start(app);
        } catch (Exception refused) {
            // Background FGS start may be refused; the catch-up above already delivered.
            PushLog.append(app, "唤醒长连接失败：" + refused.getClass().getSimpleName());
        }
        PushAlarm.schedule(app);
    }
}
