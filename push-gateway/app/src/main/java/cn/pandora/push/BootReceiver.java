package cn.pandora.push;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Restores the long connection after a reboot if the user had left push switched on. */
public final class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
        PushConfig config = new PushConfig(context);
        if (config.enabled() && config.isConfigured()) {
            PushService.start(context);
        }
    }
}
