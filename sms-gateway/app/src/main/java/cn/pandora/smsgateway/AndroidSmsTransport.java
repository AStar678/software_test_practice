package cn.pandora.smsgateway;

import java.util.ArrayList;

import android.content.Context;
import android.telephony.SmsManager;

/** The concrete transport: hand the message to the platform, which hands it to the carrier. */
public final class AndroidSmsTransport implements SmsTransport {
    private final Context context;

    public AndroidSmsTransport(Context context) {
        this.context = context.getApplicationContext();
    }

    @Override
    public Result send(String phone, String content) {
        String target = phone == null ? "" : phone.trim();
        String text = content == null ? "" : content;
        if (target.isEmpty()) return Result.fail(-1, "号码为空");
        if (text.trim().isEmpty()) return Result.fail(-1, "内容为空");
        if (text.length() > 500) return Result.fail(-2, "内容超过 500 字");
        try {
            SmsManager manager = manager();
            ArrayList<String> parts = manager.divideMessage(text);
            if (parts.size() > 10) return Result.fail(-2, "拆分后超过 10 条");
            // No PendingIntent: carrier delivery reports are unreliable on consumer SIMs. A clean
            // return here means the platform accepted the message, which is what the queue records.
            manager.sendMultipartTextMessage(target, null, parts, null, null);
            return Result.ok(0, "已提交运营商（" + parts.size() + " 条）");
        } catch (SecurityException denied) {
            return Result.fail(-3, "缺少发送短信权限");
        } catch (Exception error) {
            return Result.fail(-4, error.getClass().getSimpleName() + ": " + error.getMessage());
        }
    }

    @SuppressWarnings("deprecation")
    private SmsManager manager() {
        int subscriptionId = new GatewayConfig(context).subscriptionId();
        if (subscriptionId >= 0) {
            try {
                SmsManager scoped = SmsManager.getSmsManagerForSubscriptionId(subscriptionId);
                if (scoped != null) return scoped;
            } catch (Exception ignored) {
                // Fall through to the system default SIM.
            }
        }
        return SmsManager.getDefault();
    }
}
