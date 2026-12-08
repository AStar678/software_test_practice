package cn.pandora.smsgateway;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Restart the gateway after a reboot, but only when the operator left it enabled. */
public final class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
        GatewayConfig config = new GatewayConfig(context);
        if (config.enabled() && config.isConfigured()) {
            GatewayService.start(context);
        }
    }
}
