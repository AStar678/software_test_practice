package cn.pandora.mobile;

import android.app.*;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;
import java.net.URI;
import java.util.concurrent.*;
import org.json.*;

/**
 * Keeps one authenticated SSE connection alive in the foreground and turns every frame into a
 * system notification, exactly like a messaging client does without any third-party push SDK.
 *
 * The connection uses the same Bearer session as the app UI. On disconnect the loop backs off and
 * reconnects; every (re)connect replays the server's unread backlog, deduplicated locally by
 * notification id, so messages that arrived while offline still show up. A 15-minute allow-while-idle
 * alarm revives the whole service after the process is reclaimed; the alarm stops when the user
 * logs out.
 */
public final class PushService extends Service {
  static final String ACTION_START = "cn.pandora.mobile.push.START";
  static final String ACTION_STOP = "cn.pandora.mobile.push.STOP";
  static final String ACTION_RESTART = "cn.pandora.mobile.push.RESTART";

  private static final int SERVICE_NOTIFICATION_ID = 4201;
  private static final long RETRY_BASE_MS = 5000;
  private static final long RETRY_CAP_MS = 300000;

  private static volatile boolean alive;
  private static volatile String state = "未启动";
  private static volatile String lastError = "";
  /** notificationId -> posted system notification id, so a withdrawal can cancel the banner. */
  private static final ConcurrentMap<String, Integer> posted = new ConcurrentHashMap<>();

  private ExecutorService executor;
  private volatile boolean running;
  private PushClient client;
  private PushPrefs dedup;
  private SessionStore sessions;
  private String origin;

  public static boolean isRunning() {
    return alive;
  }

  public static String state() {
    return state;
  }

  public static String lastError() {
    return lastError;
  }

  static void start(Context context) {
    Intent intent = new Intent(context, PushService.class).setAction(ACTION_START);
    context.startForegroundService(intent);
  }

  static void stop(Context context) {
    context.startService(new Intent(context, PushService.class).setAction(ACTION_STOP));
  }

  /**
   * Drops the live connection and lets the loop reconnect, which replays the unread backlog.
   * Never stops the service first, so startForegroundService() cannot race a pending stopSelf().
   * When the service is not running this behaves like {@link #start(Context)}.
   */
  static void restart(Context context) {
    context.startForegroundService(new Intent(context, PushService.class).setAction(ACTION_RESTART));
  }

  @Override
  public void onCreate() {
    super.onCreate();
    alive = true;
    PushNotify.ensureChannels(this);
    dedup = new PushPrefs(this);
    sessions = new SessionStore(this);
    URI base = URI.create(WebUrlPolicy.normalize(BuildConfig.START_URL, BuildConfig.ALLOW_HTTP));
    origin = base.getScheme() + "://" + base.getRawAuthority();
  }

  @Override
  public int onStartCommand(Intent intent, int flags, int startId) {
    String action = intent == null ? ACTION_START : intent.getAction();
    if (ACTION_STOP.equals(action)) {
      state = "已停止";
      lastError = "";
      PushAlarm.cancel(this);
      running = false;
      PushClient current = client;
      if (current != null) current.stop();
      stopSelf();
      return START_NOT_STICKY;
    }
    if (ACTION_RESTART.equals(action) && running && executor != null) {
      // Already up: renew the foreground contract, then drop the stream so the loop
      // reconnects and replays the unread backlog without stopping the service.
      startInForeground("正在重连推送");
      PushClient current = client;
      if (current != null) current.stop();
      return START_STICKY;
    }
    // startForegroundService() must reach startForeground() quickly even when we give up right
    // away, otherwise the system kills us with a timeout.
    startInForeground("正在启动推送");
    String token = sessions.restore();
    if (token.isEmpty()) {
      state = "未登录";
      updateBanner("尚未登录，推送待命");
      stopSelf();
      return START_NOT_STICKY;
    }
    PushAlarm.schedule(this);
    if (!running) {
      running = true;
      executor = Executors.newSingleThreadExecutor();
      executor.execute(() -> loop(null));
    }
    return START_STICKY;
  }

  private void loop(String unusedToken) {
    long attempt = 0;
    while (running) {
      // The token is re-read every cycle: a re-login in the UI must switch streams mid-flight,
      // and a logout empties the store and ends the loop here.
      String token = sessions.restore();
      if (token.isEmpty()) {
        state = "未登录";
        updateBanner("尚未登录，推送待命");
        running = false;
        PushAlarm.cancel(this);
        stopSelf();
        return;
      }
      state = "连接中";
      updateBanner("正在连接服务器");
      PushClient current = new PushClient();
      client = current;
      final long failures = attempt;
      current.run(origin, token, new PushClient.Listener() {
        @Override public void onConnected() {
          state = "已连接";
          lastError = "";
          updateBanner("已连接，正在等待新通知");
        }

        @Override public void onMessage(PushEvent event) {
          handle(event);
        }

        @Override public void onDisconnected(String reason, int httpStatus) {
          if (httpStatus == 401) {
            state = "登录已过期";
            lastError = "登录已过期，请打开潘多拉重新登录。";
            updateBanner("登录已过期");
          } else if (!"已停止".equals(reason)) {
            lastError = reason;
          }
        }
      });
      client = null;
      if (!running) break;
      if ("登录已过期".equals(state)) {
        PushAlarm.cancel(PushService.this);
        running = false;
        stopSelf();
        return;
      }
      attempt = "已连接".equals(state) ? 0 : failures + 1;
      state = "重连中";
      updateBanner("连接断开，" + Math.min(RETRY_CAP_MS, RETRY_BASE_MS * (1L << Math.min(attempt, 6)) / 1000) + " 秒后重试");
      if (!sleep(Math.min(RETRY_CAP_MS, RETRY_BASE_MS * (1L << Math.min(attempt, 6))))) break;
    }
  }

  private void handle(PushEvent event) {
    if ("revoked".equals(event.type)) {
      for (String id : event.revokedIds) {
        Integer systemId = posted.remove(id);
        if (systemId != null) PushNotify.cancel(this, systemId);
      }
      return;
    }
    if (event.revoked || event.id == null || event.id.isEmpty()) return; // withdrawn before it reached us
    if (dedup.seen(event.id)) return;
    if (!PushNotify.canPost(this)) {
      // Not marked seen: frames that arrived before the user granted the notification permission
      // must replay on the next (re)connect, once posting becomes possible.
      lastError = "通知权限未开启，新通知只在应用内显示。";
      return;
    }
    dedup.markSeen(event.id);
    int systemId = PushNotify.showMessage(this, event);
    posted.put(event.id, systemId);
  }

  private boolean sleep(long millis) {
    try {
      Thread.sleep(millis);
      return running;
    } catch (InterruptedException stop) {
      Thread.currentThread().interrupt();
      return false;
    }
  }

  private void startInForeground(String text) {
    Notification banner = PushNotify.serviceNotification(this, text);
    if (Build.VERSION.SDK_INT >= 29)
      startForeground(SERVICE_NOTIFICATION_ID, banner, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
    else startForeground(SERVICE_NOTIFICATION_ID, banner);
  }

  private void updateBanner(String text) {
    NotificationManager manager = getSystemService(NotificationManager.class);
    if (manager != null) manager.notify(SERVICE_NOTIFICATION_ID, PushNotify.serviceNotification(this, text));
  }

  @Override
  public void onDestroy() {
    alive = false;
    running = false;
    PushClient current = client;
    if (current != null) current.stop();
    if (executor != null) executor.shutdownNow();
    super.onDestroy();
  }

  @Override
  public IBinder onBind(Intent intent) {
    return null;
  }

  /** Status row content for the in-app notifications panel. */
  static JSONObject statusSnapshot() {
    JSONObject status = new JSONObject();
    try {
      status.put("running", alive);
      status.put("state", state);
      status.put("error", lastError);
    } catch (JSONException ignored) {
    }
    return status;
  }
}
