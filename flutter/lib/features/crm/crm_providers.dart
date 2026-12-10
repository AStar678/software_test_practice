import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'crm_api.dart';

final crmApiProvider = Provider<CrmApi>((ref) => CrmApi(ref.watch(apiClientProvider)));

final crmSummaryProvider = FutureProvider.autoDispose<Map<String, Object?>>((ref) async {
  ref.watch(accountEpochProvider);
  return ref.watch(crmApiProvider).get('/summary');
}, retry: (_, _) => null);

Duration? crmExpiryDelay(Map<String, Object?> summary) {
  final serverNow = DateTime.tryParse(summary['serverNow']?.toString() ?? '');
  final expiry = DateTime.tryParse(summary['nextGrantExpiry']?.toString() ?? '');
  if (serverNow == null || expiry == null) return null;
  final delay = expiry.difference(serverNow);
  return delay.isNegative ? Duration.zero : delay;
}
