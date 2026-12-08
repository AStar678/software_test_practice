package cn.pandora.smsgateway;

import android.content.Context;
import android.content.SharedPreferences;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** A tiny rolling log so the phone screen can explain what the gateway is doing. */
public final class GatewayLog {
    private static final String FILE = "sms_gateway_log";
    private static final String KEY = "lines";
    private static final int MAX_LINES = 60;

    private GatewayLog() {
    }

    public static synchronized void append(Context context, String line) {
        SharedPreferences prefs = context.getApplicationContext()
                .getSharedPreferences(FILE, Context.MODE_PRIVATE);
        String stamp = new SimpleDateFormat("MM-dd HH:mm:ss", Locale.getDefault()).format(new Date());
        String merged = stamp + "  " + line + "\n" + prefs.getString(KEY, "");
        String[] lines = merged.split("\n");
        StringBuilder kept = new StringBuilder();
        for (int index = 0; index < Math.min(lines.length, MAX_LINES); index++) {
            kept.append(lines[index]).append('\n');
        }
        prefs.edit().putString(KEY, kept.toString()).apply();
    }

    public static String read(Context context) {
        return context.getApplicationContext()
                .getSharedPreferences(FILE, Context.MODE_PRIVATE)
                .getString(KEY, "");
    }

    public static void clear(Context context) {
        context.getApplicationContext()
                .getSharedPreferences(FILE, Context.MODE_PRIVATE)
                .edit().remove(KEY).apply();
    }
}
