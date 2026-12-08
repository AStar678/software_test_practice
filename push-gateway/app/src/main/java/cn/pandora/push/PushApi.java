package cn.pandora.push;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/** Catch-up endpoint: what did this device miss while it was offline. */
public final class PushApi {
    private static final int CONNECT_TIMEOUT_MS = 15000;
    private static final int READ_TIMEOUT_MS = 20000;

    public static final class Pending {
        public final List<PushEvent> items;
        public final long lastSeq;

        Pending(List<PushEvent> items, long lastSeq) {
            this.items = items;
            this.lastSeq = lastSeq;
        }
    }

    private PushApi() {
    }

    public static Pending pending(String baseUrl, String device, String token, long since)
            throws IOException {
        String url = baseUrl == null ? "" : baseUrl.trim();
        while (url.endsWith("/")) url = url.substring(0, url.length() - 1);
        if (url.isEmpty()) throw new IOException("未配置服务器地址");
        String target = url + "/api/v1/push/pending?device="
                + URLEncoder.encode(device == null ? "android" : device, "UTF-8")
                + "&since=" + Math.max(0L, since);

        HttpURLConnection connection = (HttpURLConnection) new URL(target).openConnection();
        connection.setRequestMethod("GET");
        connection.setConnectTimeout(CONNECT_TIMEOUT_MS);
        connection.setReadTimeout(READ_TIMEOUT_MS);
        connection.setRequestProperty("Accept", "application/json");
        if (token != null && !token.isEmpty()) {
            connection.setRequestProperty("X-Push-Token", token);
        }
        try {
            int status = connection.getResponseCode();
            String body = read(status >= 200 && status < 300
                    ? connection.getInputStream() : connection.getErrorStream());
            if (status < 200 || status >= 300) {
                throw new IOException("HTTP " + status + " " + body);
            }
            JSONObject payload = new JSONObject(body);
            JSONArray array = payload.optJSONArray("items");
            List<PushEvent> items = new ArrayList<>();
            if (array != null) {
                for (int index = 0; index < array.length(); index++) {
                    PushEvent event = PushEvent.parse(array.getJSONObject(index).toString());
                    if (event != null) items.add(event);
                }
            }
            return new Pending(items, payload.optLong("lastSeq", since));
        } catch (org.json.JSONException invalid) {
            throw new IOException("响应不是合法 JSON: " + invalid.getMessage(), invalid);
        } finally {
            connection.disconnect();
        }
    }

    private static String read(InputStream stream) throws IOException {
        if (stream == null) return "";
        try (InputStream input = stream; ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096];
            int count;
            while ((count = input.read(buffer)) != -1) out.write(buffer, 0, count);
            return out.toString(StandardCharsets.UTF_8.name());
        }
    }
}
