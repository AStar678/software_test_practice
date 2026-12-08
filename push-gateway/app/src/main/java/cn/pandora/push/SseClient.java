package cn.pandora.push;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

/**
 * Minimal Server-Sent-Events client on top of HttpURLConnection, so the app needs no
 * third-party library. One instance = one connection attempt.
 */
public final class SseClient {
    public interface Listener {
        void onConnected();

        void onMessage(PushEvent event);

        void onDisconnected(String reason);
    }

    private static final int CONNECT_TIMEOUT_MS = 15000;
    private static final int READ_TIMEOUT_MS = 75000;

    private volatile boolean stopped;
    private volatile HttpURLConnection connection;

    /** Aborts the blocking read; the worker thread then unwinds normally. */
    public void stop() {
        stopped = true;
        HttpURLConnection current = connection;
        if (current != null) {
            try {
                current.disconnect();
            } catch (Exception ignored) {
            }
        }
    }

    public void run(String baseUrl, String device, String token, long since, Listener listener) {
        String url = baseUrl == null ? "" : baseUrl.trim();
        if (url.isEmpty()) {
            listener.onDisconnected("未配置服务器地址");
            return;
        }
        while (url.endsWith("/")) url = url.substring(0, url.length() - 1);
        try {
            String target = url + "/api/v1/push/stream?device="
                    + URLEncoder.encode(device == null ? "android" : device, "UTF-8")
                    + "&since=" + Math.max(0L, since);
            HttpURLConnection conn = (HttpURLConnection) new URL(target).openConnection();
            connection = conn;
            conn.setRequestMethod("GET");
            conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
            conn.setReadTimeout(READ_TIMEOUT_MS);
            conn.setRequestProperty("Accept", "text/event-stream");
            conn.setRequestProperty("Cache-Control", "no-cache");
            if (token != null && !token.isEmpty()) {
                conn.setRequestProperty("X-Push-Token", token);
            }
            int status = conn.getResponseCode();
            if (status != 200) {
                String body = readFully(conn.getErrorStream());
                listener.onDisconnected("HTTP " + status + (body.isEmpty() ? "" : " " + body));
                return;
            }
            listener.onConnected();
            readStream(conn.getInputStream(), listener);
            listener.onDisconnected(stopped ? "已停止" : "服务器关闭了连接");
        } catch (Exception error) {
            listener.onDisconnected(stopped ? "已停止" : describe(error));
        } finally {
            HttpURLConnection conn = connection;
            connection = null;
            if (conn != null) {
                try {
                    conn.disconnect();
                } catch (Exception ignored) {
                }
            }
        }
    }

    private void readStream(InputStream input, Listener listener) throws IOException {
        BufferedReader reader = new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8));
        String eventName = null;
        StringBuilder data = new StringBuilder();
        String line;
        while (!stopped && (line = reader.readLine()) != null) {
            if (line.isEmpty()) {
                if (data.length() > 0) dispatch(eventName, data.toString(), listener);
                eventName = null;
                data.setLength(0);
                continue;
            }
            if (line.startsWith(":")) continue; // heartbeat
            if (line.startsWith("event:")) {
                eventName = line.substring(6).trim();
            } else if (line.startsWith("data:")) {
                if (data.length() > 0) data.append('\n');
                data.append(line.substring(5).trim());
            }
        }
    }

    private void dispatch(String eventName, String payload, Listener listener) {
        if (eventName != null && !eventName.equals("push") && !eventName.equals("message")) return;
        PushEvent event = PushEvent.parse(payload);
        if (event != null) listener.onMessage(event);
    }

    private static String describe(Throwable error) {
        String message = error.getMessage();
        if (message == null || message.trim().isEmpty()) return error.getClass().getSimpleName();
        return message;
    }

    private static String readFully(InputStream stream) {
        if (stream == null) return "";
        try (InputStream input = stream; ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[2048];
            int count;
            while ((count = input.read(buffer)) != -1) out.write(buffer, 0, count);
            return out.toString(StandardCharsets.UTF_8.name());
        } catch (IOException ignored) {
            return "";
        }
    }
}
