import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../notifications/domain/notification_record.dart';
import '../notifications/presentation/notifications_providers.dart';
import '../tasks/presentation/task_providers.dart';

final unreadBadge = NotifierProvider<EntryCount, bool>(() => EntryCount(false));
final reviewBadge = NotifierProvider<EntryCount, bool>(() => EntryCount(true));

class EntryCount extends Notifier<bool> {
  EntryCount(this.reviews);
  final bool reviews;
  int _generation = 0;
  bool _loading = false;

  @override
  bool build() {
    ref.watch(accountEpochProvider);
    final user = ref.watch(currentUserProvider);
    _loading = false;
    final generation = ++_generation;
    if (user != null) {
      Future.microtask(() {
        if (ref.mounted && generation == _generation) refresh();
      });
    }
    return false;
  }

  Future<bool> _hasPending(int generation) async {
    final api = ref.read(approvalsApiProvider);
    var offset = 0;
    while (true) {
      final page = await api.list(mine: 'reviewer', offset: offset);
      if (!ref.mounted || generation != _generation) return false;
      if (page.pendingCount case final count?) return count > 0;
      if (page.items.any((item) => item.isPending)) return true;
      final next = page.nextOffset ?? offset + page.items.length;
      if (next <= offset || (page.nextOffset == null && next >= page.total)) {
        return false;
      }
      offset = next;
    }
  }

  Future<void> refresh({bool afterWrite = false}) async {
    if ((_loading && !afterWrite) || ref.read(currentUserProvider) == null) {
      return;
    }
    _loading = true;
    final generation = ++_generation;
    try {
      final bool visible;
      if (reviews) {
        visible = await _hasPending(generation);
      } else {
        final page = await ref
            .read(notificationsApiProvider)
            .list(
              read: NotificationReadFilter.all,
              category: NotificationCategory.all,
              offset: 0,
              limit: 1,
            );
        visible = page.unreadCount > 0;
      }
      if (ref.mounted && generation == _generation) state = visible;
    } catch (_) {
      // A transient error says nothing about the last known count.
    } finally {
      if (generation == _generation) _loading = false;
    }
  }
}

class EntryBadge extends ConsumerStatefulWidget {
  const EntryBadge(this.icon, {super.key, this.reviews = false});
  final IconData icon;
  final bool reviews;
  @override
  ConsumerState<EntryBadge> createState() => _EntryBadgeState();
}

class _EntryBadgeState extends ConsumerState<EntryBadge>
    with WidgetsBindingObserver {
  NotifierProvider<EntryCount, bool> get provider =>
      widget.reviews ? reviewBadge : unreadBadge;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (mounted) ref.read(provider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(provider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: ref.watch(provider),
    backgroundColor: Colors.red,
    child: Icon(widget.icon),
  );
}
