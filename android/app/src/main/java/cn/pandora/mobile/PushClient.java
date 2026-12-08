package cn.pandora.mobile;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;

/**
 * Minimal Server-Sent-Events client over HttpURLConnection: one instance equals one connection
 * attempt, no third-party dependency. The server keeps the response open and comments a heartbeat
 * every 15 seconds; a read timeout well above that window is the broken-connection detector.
 */
final class PushClient {
  interface Listener {
    void onConnected();

    void onMessage(PushEvent event);

    /**
     * The connection ended. {@code httpStatus} is 0 for network failures, 401 when the session
     * behind the stream is no longer valid.
     */
    void onDisconnected(String reason, int httpStatus);
  }

  private static final int CONNECT_TIMEOUT_MS = 15000;
  private static final int READ_TIMEOUT_MS = 75000;

  private volatile boolean stopped;
  private volatile HttpURLConnection connection;

  /** Aborts the blocking read; the worker thread then unwinds normally. */
  void stop() {
    stopped = true;
    HttpURLConnection current = connection;
    if (current != null) {
      try {
        current.disconnect();
      } catch (Exception ignored) {
      }
    }
  }

  void run(String origin, String token, Listener listener) {
    try {
      URI base = URI.create(origin);
      URL target = new URI(base.getScheme(), base.getRawAuthority(), "/api/v1/notifications/stream",
          null, null).toURL();
      HttpURLConnection conn = (HttpURLConnection) target.openConnection();
      connection = conn;
      conn.setRequestMethod("GET");
      conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
      conn.setReadTimeout(READ_TIMEOUT_MS);
      conn.setRequestProperty("Accept", "text/event-stream");
      conn.setRequestProperty("Cache-Control", "no-cache");
      if (token != null && !token.isEmpty()) conn.setRequestProperty("Authorization", "Bearer " + token);
      int status = conn.getResponseCode();
      if (status != 200) {
        String body = readFully(status >= 400 ? conn.getErrorStream() : conn.getInputStream());
        String reason = body.isEmpty() ? "HTTP " + status : "HTTP " + status + " " + body;
        listener.onDisconnected(reason, status);
        return;
      }
      listener.onConnected();
      readStream(conn.getInputStream(), listener);
      listener.onDisconnected(stopped ? "已停止" : "服务器关闭了连接", 0);
    } catch (Exception error) {
      listener.onDisconnected(stopped ? "已停止" : describe(error), 0);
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
      if (line.startsWith(":")) continue; // heartbeat comment
      if (line.startsWith("event:")) {
        eventName = line.substring(6).trim();
      } else if (line.startsWith("data:")) {
        if (data.length() > 0) data.append('\n');
        data.append(line.substring(5).trim());
      }
    }
  }

  private void dispatch(String eventName, String payload, Listener listener) {
    if (eventName != null && !eventName.equals("notification") && !eventName.equals("revoked")) return;
    PushEvent event = PushEvent.parse(payload);
    if (event != null) listener.onMessage(event);
  }

  private static String describe(Throwable error) {
    String message = error.getMessage();
    return message == null || message.trim().isEmpty() ? error.getClass().getSimpleName() : message;
  }

  private static String readFully(InputStream stream) {
    if (stream == null) return "";
    try (InputStream input = stream; ByteArrayOutputStream out = new ByteArrayOutputStream()) {
      byte[] buffer = new byte[2048];
      int count;
      while ((count = input.read(buffer)) != -1) out.write(buffer, 0, count);
      String text = out.toString(StandardCharsets.UTF_8.name());
      return text.length() > 160 ? text.substring(0, 160) : text;
    } catch (IOException ignored) {
      return "";
    }
  }
}
