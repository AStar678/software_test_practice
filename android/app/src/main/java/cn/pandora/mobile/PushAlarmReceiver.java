package cn.pandora.mobile;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Fires from AlarmManager while the device idles. The service re-reads the session itself, so a
 * logged-out device stays quiet and re-arms nothing.
 */
public final class PushAlarmReceiver extends BroadcastReceiver {
  @Override
  public void onReceive(Context context, Intent intent) {
    if (!PushAlarm.ACTION.equals(intent.getAction())) return;
    if (PushService.isRunning()) return;
    PushService.start(context);
    PushAlarm.schedule(context);
  }
}
