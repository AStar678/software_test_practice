package cn.pandora.mobile;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.LinkedHashSet;
import java.util.Set;
import org.json.*;

/**
 * Small local memory for the push client: which notification ids have already been announced on this
 * phone. Nothing here is a credential — only dedup ids, so reconnects and alarm revivals replay the
 * unread backlog without ringing the same message twice.
 */
final class PushPrefs {
  /** Keep the ring small; unread copies expire server-side anyway. */
  private static final int CAP = 300;
  private final SharedPreferences prefs;

  PushPrefs(Context context) {
    prefs = context.getSharedPreferences("pandora_push", Context.MODE_PRIVATE);
  }

  boolean seen(String id) {
    return ids().contains(id);
  }

  void markSeen(String id) {
    Set<String> ids = ids();
    if (!ids.add(id)) return;
    while (ids.size() > CAP) ids.remove(ids.iterator().next());
    JSONArray array = new JSONArray();
    for (String value : ids) array.put(value);
    prefs.edit().putString("seen", array.toString()).apply();
  }

  private Set<String> ids() {
    Set<String> ids = new LinkedHashSet<>();
    try {
      JSONArray array = new JSONArray(prefs.getString("seen", "[]"));
      for (int i = 0; i < array.length(); i++) {
        String value = array.optString(i);
        if (!value.isEmpty()) ids.add(value);
      }
    } catch (JSONException ignored) {
    }
    return ids;
  }
}
