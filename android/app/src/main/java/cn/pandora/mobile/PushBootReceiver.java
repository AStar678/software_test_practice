package cn.pandora.mobile;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Restarts the push stream after a reboot, the same way the app restores the login session when it
 * is opened: the stored Bearer token is encrypted in the Android Keystore, so the stream can come
 * back without asking the user to log in again. On devices that block auto-start by default the
 * first manual launch re-arms everything.
 */
public final class PushBootReceiver extends BroadcastReceiver {
  @Override
  public void onReceive(Context context, Intent intent) {
    if (!Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
    new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> {
      if (!PushService.isRunning() && !new SessionStore(context).restore().isEmpty())
        PushService.start(context);
    }, 8000L);
  }
}
