import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'crm_api.dart';

final crmApiProvider = Provider<CrmApi>((ref) => CrmApi(ref.watch(apiClientProvider)));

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
