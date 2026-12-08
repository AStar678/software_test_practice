package cn.pandora.smsgateway;

import android.content.Context;
import android.content.SharedPreferences;

/** All gateway settings live in one place so the service and the screen never disagree. */
public final class GatewayConfig {
    public static final int DEFAULT_POLL_SECONDS = 5;
    private static final String FILE = "sms_gateway_config";

    private final SharedPreferences prefs;

    public GatewayConfig(Context context) {
        this.prefs = context.getApplicationContext().getSharedPreferences(FILE, Context.MODE_PRIVATE);
    }

    public String baseUrl() {
        return clean(prefs.getString("baseUrl", ""));
    }

    public void setBaseUrl(String value) {
        prefs.edit().putString("baseUrl", clean(value)).apply();
    }

    public String token() {
        return clean(prefs.getString("token", ""));
    }

    public void setToken(String value) {
        prefs.edit().putString("token", clean(value)).apply();
    }

    /** -1 means "whatever SIM the system uses for SMS". */
    public int subscriptionId() {
        return prefs.getInt("subscriptionId", -1);
    }

    public void setSubscriptionId(int value) {
        prefs.edit().putInt("subscriptionId", value).apply();
    }

    public int pollSeconds() {
        int value = prefs.getInt("pollSeconds", DEFAULT_POLL_SECONDS);
        return Math.max(3, Math.min(300, value));
    }

    public void setPollSeconds(int value) {
        prefs.edit().putInt("pollSeconds", Math.max(3, Math.min(300, value))).apply();
    }

    public boolean enabled() {
        return prefs.getBoolean("enabled", false);
    }

    public void setEnabled(boolean value) {
        prefs.edit().putBoolean("enabled", value).apply();
    }

    public boolean isConfigured() {
        return !baseUrl().isEmpty() && !token().isEmpty();
    }

    private static String clean(String value) {
        return value == null ? "" : value.trim();
    }
}
