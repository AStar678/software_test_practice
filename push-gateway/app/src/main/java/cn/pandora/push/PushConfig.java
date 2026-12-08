package cn.pandora.push;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;

/** Local settings of the push client: where to connect and who this device is. */
public final class PushConfig {
    private static final String STORE = "pandora_push";
    private static final String KEY_BASE_URL = "base_url";
    private static final String KEY_DEVICE = "device";
    private static final String KEY_TOKEN = "token";
    private static final String KEY_ENABLED = "enabled";
    private static final String KEY_LAST_SEQ = "last_seq";

    private final SharedPreferences prefs;

    public PushConfig(Context context) {
        this.prefs = context.getApplicationContext().getSharedPreferences(STORE, Context.MODE_PRIVATE);
    }

    public String baseUrl() {
        return prefs.getString(KEY_BASE_URL, "").trim();
    }

    /** Falls back to the phone model so a fresh install is already identifiable. */
    public String device() {
        String saved = prefs.getString(KEY_DEVICE, "").trim();
        if (!saved.isEmpty()) return saved;
        String model = Build.MODEL == null ? "android" : Build.MODEL.trim();
        if (model.isEmpty()) return "android";
        return model.replaceAll("\\s+", "-");
    }

    public String token() {
        return prefs.getString(KEY_TOKEN, "").trim();
    }

    public boolean enabled() {
        return prefs.getBoolean(KEY_ENABLED, false);
    }

    public boolean isConfigured() {
        return !baseUrl().isEmpty();
    }

    public void save(String baseUrl, String device, String token) {
        String url = baseUrl == null ? "" : baseUrl.trim();
        while (url.endsWith("/")) url = url.substring(0, url.length() - 1);
        prefs.edit()
                .putString(KEY_BASE_URL, url)
                .putString(KEY_DEVICE, device == null ? "" : device.trim())
                .putString(KEY_TOKEN, token == null ? "" : token.trim())
                .apply();
    }

    public void setEnabled(boolean value) {
        prefs.edit().putBoolean(KEY_ENABLED, value).apply();
    }

    /** Highest message sequence this device has already shown; drives catch-up after downtime. */
    public long lastSeq() {
        return prefs.getLong(KEY_LAST_SEQ, 0L);
    }

    public void setLastSeq(long value) {
        prefs.edit().putLong(KEY_LAST_SEQ, value).apply();
    }
}
