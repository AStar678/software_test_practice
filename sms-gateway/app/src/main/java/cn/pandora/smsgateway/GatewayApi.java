package cn.pandora.smsgateway;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/** Minimum HTTP contract with the Pandora backend; no third-party library on purpose. */
public final class GatewayApi {
    private static final int TIMEOUT_MS = 10000;

    private final String baseUrl;
    private final String token;

    public GatewayApi(String baseUrl, String token) {
        this.baseUrl = normalize(baseUrl);
        this.token = token == null ? "" : token;
    }

    public List<SmsTask> pending(int limit) throws IOException {
        int size = Math.max(1, Math.min(10, limit));
        HttpURLConnection connection = open("/api/v1/gateway/sms/pending?limit=" + size, "GET");
        try {
            int status = connection.getResponseCode();
            String body = read(status >= 200 && status < 300 ? connection.getInputStream() : connection.getErrorStream());
            if (status < 200 || status >= 300) throw new IOException("HTTP " + status + " " + body);
            JSONObject payload = new JSONObject(body);
            JSONArray items = payload.optJSONArray("items");
            List<SmsTask> tasks = new ArrayList<>();
            if (items == null) return tasks;
            for (int index = 0; index < items.length(); index++) {
                JSONObject item = items.getJSONObject(index);
                tasks.add(new SmsTask(item.getString("id"), item.getString("phone"), item.getString("content")));
            }
            return tasks;
        } catch (org.json.JSONException invalid) {
            throw new IOException("响应不是合法 JSON: " + invalid.getMessage(), invalid);
        } finally {
            connection.disconnect();
        }
    }

    public void ack(String id, boolean ok, int code, String detail) throws IOException {
        JSONObject payload = new JSONObject();
        try {
            payload.put("status", ok ? "SENT" : "FAILED");
            payload.put("resultCode", code);
            payload.put("detail", detail == null ? "" : detail);
        } catch (org.json.JSONException impossible) {
            throw new IOException(impossible);
        }
        HttpURLConnection connection = open("/api/v1/gateway/sms/" + id + "/ack", "POST");
        try {
            connection.setDoOutput(true);
            byte[] bytes = payload.toString().getBytes(StandardCharsets.UTF_8);
            connection.setFixedLengthStreamingMode(bytes.length);
            try (OutputStream out = connection.getOutputStream()) {
                out.write(bytes);
            }
            int status = connection.getResponseCode();
            if (status < 200 || status >= 300) {
                throw new IOException("回执失败 HTTP " + status + " " + read(connection.getErrorStream()));
            }
        } finally {
            connection.disconnect();
        }
    }

    private HttpURLConnection open(String path, String method) throws IOException {
        if (baseUrl.isEmpty()) throw new IOException("未配置服务器地址");
        HttpURLConnection connection = (HttpURLConnection) new URL(baseUrl + path).openConnection();
        connection.setRequestMethod(method);
        connection.setConnectTimeout(TIMEOUT_MS);
        connection.setReadTimeout(TIMEOUT_MS);
        connection.setRequestProperty("Accept", "application/json");
        connection.setRequestProperty("X-Gateway-Token", token);
        if ("POST".equals(method)) {
            connection.setRequestProperty("Content-Type", "application/json; charset=utf-8");
        }
        return connection;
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

    private static String normalize(String value) {
        String url = value == null ? "" : value.trim();
        while (url.endsWith("/")) url = url.substring(0, url.length() - 1);
        return url;
    }
}
