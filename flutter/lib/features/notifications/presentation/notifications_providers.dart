import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/notifications_api.dart';
import '../domain/notification_record.dart';

final notificationsApiProvider = Provider<NotificationsApi>((ref) {
  return NotificationsApi(client: ref.watch(apiClientProvider));
});

/// 首页右上角通知未读数：用于显示未读红点。
final unreadNotificationCountProvider =
    AsyncNotifierProvider<UnreadNotificationCountNotifier, int>(
      UnreadNotificationCountNotifier.new,
    );

class UnreadNotificationCountNotifier extends AsyncNotifier<int> {
  @override
  Future<int> build() async {
    ref.watch(accountEpochProvider);
    try {
      return await _load();
    } catch (_) {
      // 未读数只用于红点提示，读取失败不进入错误态也不触发自动重试。
      return 0;
    }
  }

  Future<int> _load() async {
    final page = await ref
        .read(notificationsApiProvider)
        .list(
          read: NotificationReadFilter.all,
          category: NotificationCategory.all,
          offset: 0,
          limit: 1,
        );
    return page.unreadCount;
  }

  /// 静默刷新：失败时保留上一次的未读数，不打断首页。
  Future<void> refresh() async {
    final previous = state.asData?.value ?? 0;
    try {
      state = AsyncData(await _load());
    } catch (_) {
      state = AsyncData(previous);
    }
  }

  /// 通知页已取得最新未读数时直接同步，避免重复请求。
  void sync(int count) {
    final safe = count < 0 ? 0 : count;
    if (state.asData?.value != safe) state = AsyncData(safe);
  }
}
