import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'crm_api.dart';

final crmApiProvider = Provider<CrmApi>((ref) => CrmApi(ref.watch(apiClientProvider)));

typedef CrmAccess = ({String customerId, String category, String action});

final crmAccessProvider = Provider.autoDispose.family<bool, CrmAccess>((ref, access) {
  final summary = ref.watch(crmSummaryProvider);
  final now = ref.watch(_crmGrantClockProvider).value;
  return _crmAllows(summary, access, now);
});

final _crmGrantClockProvider = StreamProvider.autoDispose<DateTime?>((ref) {
  final data = ref.watch(crmSummaryProvider.select((summary) => summary.asData?.value));
  final now = DateTime.tryParse(data?['serverNow']?.toString() ?? '');
  if (now == null) return Stream.value(null);
  final grants = data?['grants'];
  final deadlines = grants is List
      ? grants.whereType<Map>()
          .map((grant) => DateTime.tryParse(grant['expiresAt']?.toString() ?? ''))
          .whereType<DateTime>().where((end) => end.isAfter(now)).toSet().toList()
      : <DateTime>[];
  deadlines.sort();
  final clock = StreamController<DateTime?>();
  clock.add(now);
  final timers = <Timer>[];
  for (final end in deadlines) {
    timers.add(Timer(end.difference(now), () => clock.add(end)));
  }
  ref.onDispose(() {
    for (final timer in timers) {
      timer.cancel();
    }
    unawaited(clock.close());
  });
  return clock.stream;
});

bool _crmAllows(AsyncValue<Map<String, Object?>> summary, CrmAccess access, DateTime? now) {
  final data = summary.asData?.value;
  if (data == null || data['entryVisible'] != true) return false;
  if (data['founder'] == true) return true;
  final scope = data['customerScope'];
  if (scope is! Map || (scope['all'] != true &&
      !(scope['customerIds'] is List && (scope['customerIds'] as List).contains(access.customerId)))) {
    return false;
  }
  final grants = data['grants'];
  if (grants is! List) return false;
  final scoped = grants.whereType<Map>().where((grant) {
    final end = DateTime.tryParse(grant['expiresAt']?.toString() ?? '');
    return (grant['allCustomers'] == true || grant['customerId'] == access.customerId) &&
        (end == null || now == null || end.isAfter(now));
  });
  return scoped.any((grant) => grant['category'] == 'profile' &&
      grant['action'] == 'read' && (grant['collection'] == true || grant['fieldKey'] == 'name')) &&
      scoped.any((grant) =>
      grant['category'] == access.category && grant['action'] == access.action &&
      grant['collection'] == true);
}

final crmSummaryProvider = FutureProvider.autoDispose<Map<String, Object?>>((ref) async {
  ref.watch(accountEpochProvider);
  final api = ref.watch(crmApiProvider);
  Timer? timer;
  var disposed = false;
  var listening = true;
  Duration? delay;
  void schedule() {
    timer?.cancel();
    final interval = delay;
    if (interval != null) timer = Timer(interval, ref.invalidateSelf);
  }
  ref.onCancel(() {
    listening = false;
    timer?.cancel();
  });
  ref.onResume(() {
    listening = true;
    schedule();
  });
  ref.onDispose(() {
    disposed = true;
    timer?.cancel();
  });
  final summary = await api.get('/summary');
  final expiry = crmExpiryDelay(summary);
  const pollInterval = Duration(seconds: 5);
  delay = expiry != null && expiry < pollInterval ? expiry : pollInterval;
  if (!disposed && listening) schedule();
  return summary;
}, retry: (_, _) => null);

final crmCustomerProvider = FutureProvider.autoDispose
    .family<Map<String, Object?>?, String>((ref, id) async {
  ref.watch(accountEpochProvider);
  final summary = ref.watch(crmSummaryProvider);
  if (summary.isLoading || summary.asData?.value['entryVisible'] != true) return null;
  return ref.watch(crmApiProvider).get('/customers/$id');
}, retry: (_, _) => null);

Duration? crmExpiryDelay(Map<String, Object?> summary) {
  final serverNow = DateTime.tryParse(summary['serverNow']?.toString() ?? '');
  final expiry = DateTime.tryParse(summary['nextGrantExpiry']?.toString() ?? '');
  if (serverNow == null || expiry == null) return null;
  final delay = expiry.difference(serverNow);
  return delay.isNegative ? Duration.zero : delay;
}
