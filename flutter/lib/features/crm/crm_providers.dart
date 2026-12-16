import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'crm_api.dart';

final crmApiProvider = Provider<CrmApi>((ref) => CrmApi(ref.watch(apiClientProvider)));

typedef CrmAccess = ({String customerId, String category, String action});

const crmProfileReadFields = [
  'kind', 'name', 'phone', 'email', 'profileSource', 'remarks', 'createdAt',
];
const crmContactReadFields = ['name', 'title', 'phone', 'email'];

List<Map<String, Object?>> _crmGrantRows(Object? value) => value is List
    ? [for (final row in value) if (row is Map) Map<String, Object?>.from(row)]
    : const [];

bool _crmGrantCoversScope(Map<String, Object?> grant, String? customerId) {
  if (grant['allCustomers'] == true) return true;
  return customerId != null && grant['customerId'] == customerId;
}

bool _crmGrantActive(Map<String, Object?> grant, DateTime? now) {
  final end = DateTime.tryParse(grant['expiresAt']?.toString() ?? '');
  return end == null || now == null || end.isAfter(now);
}

bool _crmIsNameGrant(Map<String, Object?> grant) =>
    grant['category'] == 'profile' && grant['action'] == 'read' &&
    (grant['fieldKey'] == null || grant['fieldKey'] == '' || grant['fieldKey'] == 'name');

bool _crmNeedsName(Map<String, Object?> grant) =>
    !_crmIsNameGrant(grant);

bool _crmNameCoversGrant(
    Map<String, Object?> summary, Map<String, Object?> grant, DateTime? now) {
  if (summary['founder'] == true) return true;
  for (final name in _crmGrantRows(summary['grants'])) {
    if (!_crmIsNameGrant(name) || !_crmGrantActive(name, now)) continue;
    // A company-wide name grant covers a selected customer; a selected name grant only
    // covers that same customer and can never cover a company-wide business grant.
    if (name['allCustomers'] == true) return true;
    if (grant['allCustomers'] != true && name['customerId'] == grant['customerId']) return true;
  }
  return false;
}

Iterable<Map<String, Object?>> crmEffectiveGrants(
    Map<String, Object?> summary, DateTime? now) sync* {
  if (summary['founder'] == true) return;
  for (final grant in _crmGrantRows(summary['grants'])) {
    if (!_crmGrantActive(grant, now)) continue;
    if (_crmNeedsName(grant) && !_crmNameCoversGrant(summary, grant, now)) continue;
    yield grant;
  }
}

bool crmCustomerNameReadable(
    Map<String, Object?> summary, String customerId, DateTime? now) {
  if (summary['founder'] == true) return true;
  for (final grant in _crmGrantRows(summary['grants'])) {
    if (!_crmIsNameGrant(grant) || !_crmGrantActive(grant, now)) continue;
    if (_crmGrantCoversScope(grant, customerId)) return true;
  }
  return false;
}

/// Null represents company-wide name authority.
final crmCustomerNameScopeProvider = Provider.autoDispose<Set<String>?>((ref) {
  final summary = ref.watch(crmSummaryViewProvider).value;
  final now = ref.watch(crmGrantClockProvider).value;
  if (summary == null || summary['entryVisible'] != true) return const {};
  if (summary['founder'] == true) return null;
  final customers = <String>{};
  for (final grant in _crmGrantRows(summary['grants'])) {
    if (!_crmIsNameGrant(grant) || !_crmGrantActive(grant, now)) continue;
    if (grant['allCustomers'] == true) return null;
    final id = grant['customerId'];
    if (id is String) customers.add(id);
  }
  return customers;
});

typedef CrmSearchFieldScope = ({String category, String field, String? customerId});

final crmCustomerSearchScopeProvider =
    Provider.autoDispose<Set<CrmSearchFieldScope>?>((ref) {
  final summary = ref.watch(crmSummaryViewProvider).value;
  final now = ref.watch(crmGrantClockProvider).value;
  if (summary == null || summary['entryVisible'] != true) return const {};
  if (summary['founder'] == true) return null;

  final scopes = <CrmSearchFieldScope>{};
  for (final grant in crmEffectiveGrants(summary, now)) {
    if (grant['action'] != 'read') continue;
    final category = crmTextValue(grant['category']);
    final searchFields = switch (category) {
      'profile' => const ['phone', 'email'],
      'contact' => crmContactReadFields,
      _ => const <String>[],
    };
    final fieldKey = crmTextValue(grant['fieldKey']);
    final customerId = grant['allCustomers'] == true ? null : grant['customerId'];
    if (grant['allCustomers'] != true && customerId is! String) continue;
    for (final field in searchFields) {
      if (fieldKey.isEmpty || fieldKey == field) {
        scopes.add((category: category, field: field, customerId: customerId as String?));
      }
    }
  }
  return {
    for (final scope in scopes)
      if (scope.customerId == null ||
          !scopes.contains((category: scope.category, field: scope.field, customerId: null)))
        scope,
  };
});

Set<String> crmReadableProfileFields(
    Map<String, Object?> summary, String customerId, DateTime? now) {
  if (summary['founder'] == true) return crmProfileReadFields.toSet();
  final fields = <String>{};
  for (final grant in crmEffectiveGrants(summary, now)) {
    if (grant['category'] != 'profile' || grant['action'] != 'read') continue;
    if (!_crmGrantCoversScope(grant, customerId)) continue;
    if (grant['collection'] == true || crmTextValue(grant['fieldKey']).isEmpty) {
      return crmProfileReadFields.toSet();
    }
    fields.add(crmTextValue(grant['fieldKey']));
  }
  return fields;
}

Set<String> crmReadableContactFields(
    Map<String, Object?> summary, String customerId, DateTime? now) {
  if (summary['founder'] == true) return crmContactReadFields.toSet();
  final fields = <String>{};
  for (final grant in crmEffectiveGrants(summary, now)) {
    if (grant['category'] != 'contact' || grant['action'] != 'read') continue;
    if (!_crmGrantCoversScope(grant, customerId)) continue;
    if (grant['collection'] == true || crmTextValue(grant['fieldKey']).isEmpty) {
      return crmContactReadFields.toSet();
    }
    fields.add(crmTextValue(grant['fieldKey']));
  }
  return fields;
}

/// Null means every field of the source is readable; an empty set means none.
Set<String>? crmReadableSourceFields(Map<String, Object?> summary,
    String customerId, String sourceKey, DateTime? now) {
  if (summary['founder'] == true) return null;
  Set<String>? fields;
  for (final grant in crmEffectiveGrants(summary, now)) {
    if (grant['category'] != 'source' || grant['action'] != 'read') continue;
    if (crmTextValue(grant['sourceKey']) != sourceKey) continue;
    if (!_crmGrantCoversScope(grant, customerId)) continue;
    if (grant['collection'] == true || crmTextValue(grant['fieldKey']).isEmpty) return null;
    (fields ??= <String>{}).add(crmTextValue(grant['fieldKey']));
  }
  return fields ?? const <String>{};
}

String crmTextValue(Object? value) => value?.toString() ?? '';

/// The ordinary task form still uses the legacy link category. It is deliberately not part of the
/// CRM grant catalogue, so the server exposes it separately and fixtures may still use `grants`.
List<Map<String, Object?>> crmTaskLinkGrants(Map<String, Object?>? summary) {
  if (summary == null) return const [];
  final raw = summary['taskLinkGrants'] ?? summary['grants'];
  return [
    for (final grant in _crmGrantRows(raw))
      if (grant['category'] == 'task_link') grant,
  ];
}

final crmAccessProvider = Provider.autoDispose.family<bool, CrmAccess>((ref, access) {
  final summary = ref.watch(crmSummaryViewProvider);
  final now = ref.watch(crmGrantClockProvider).value;
  return _crmAllows(summary.value, access, now);
});

final crmGrantClockProvider = StreamProvider.autoDispose<DateTime?>((ref) {
  final data = ref.watch(crmSummaryViewProvider.select((summary) => summary.asData?.value));
  final now = DateTime.tryParse(data?['serverNow']?.toString() ?? '');
  if (now == null) return Stream.value(null);
  final deadlines = <DateTime>[];
  for (final key in const ['grants', 'taskLinkGrants']) {
    final grants = data?[key];
    if (grants is! List) continue;
    for (final grant in grants.whereType<Map>()) {
      final end = DateTime.tryParse(grant['expiresAt']?.toString() ?? '');
      if (end != null && end.isAfter(now)) deadlines.add(end);
    }
  }
  deadlines.sort();
  final clock = StreamController<DateTime?>();
  clock.add(now);
  final timers = <Timer>[];
  for (final end in deadlines.toSet()) {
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

bool _crmAllows(
    Map<String, Object?>? data, CrmAccess access, DateTime? now) {
  if (data == null || data['entryVisible'] != true) return false;
  if (data['founder'] == true) return true;
  final scope = data['customerScope'];
  if (scope is! Map || (scope['all'] != true &&
      !(scope['customerIds'] is List && (scope['customerIds'] as List).contains(access.customerId)))) {
    return false;
  }
  if (!crmCustomerNameReadable(data, access.customerId, now)) return false;
  return crmEffectiveGrants(data, now).any((grant) =>
      _crmGrantCoversScope(grant, access.customerId) &&
      grant['category'] == access.category &&
      grant['action'] == access.action &&
      (access.category == 'profile' ? true : grant['collection'] == true));
}

final crmSummaryProvider = FutureProvider.autoDispose<Map<String, Object?>>((ref) async {
  final epoch = ref.watch(accountEpochProvider);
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
  summary['_accountEpoch'] = epoch;
  final expiry = crmExpiryDelay(summary);
  const pollInterval = Duration(seconds: 5);
  delay = expiry != null && expiry < pollInterval ? expiry : pollInterval;
  if (!disposed && listening) schedule();
  return summary;
}, retry: (_, _) => null);

/// Account changes invalidate the summary provider, but Riverpod keeps the previous value while
/// that refresh is in flight. Never expose data bearing a stale account marker. A failed permission
/// check likewise drops the old value so callers can show a retry instead of stale authority.
final crmSummaryViewProvider = Provider.autoDispose<AsyncValue<Map<String, Object?>>>((ref) {
  final epoch = ref.watch(accountEpochProvider);
  final summary = ref.watch(crmSummaryProvider);
  if (summary.hasError) {
    return AsyncError<Map<String, Object?>>(
      summary.error!, summary.stackTrace ?? StackTrace.current);
  }
  final data = summary.value;
  if (data == null) return summary;
  if (data['_accountEpoch'] != epoch) {
    return const AsyncLoading<Map<String, Object?>>();
  }
  return summary;
});

final crmCustomerProvider = FutureProvider.autoDispose
    .family<Map<String, Object?>?, String>((ref, id) async {
  final epoch = ref.watch(accountEpochProvider);
  final summary = ref.watch(crmSummaryViewProvider).value;
  final now = ref.watch(crmGrantClockProvider).value;
  if (summary == null || summary['entryVisible'] != true) return null;
  if (!crmCustomerNameReadable(summary, id, now)) return null;
  final customer = await ref.watch(crmApiProvider).get('/customers/$id');
  customer['_accountEpoch'] = epoch;
  return customer;
}, retry: (_, _) => null);

Duration? crmExpiryDelay(Map<String, Object?> summary) {
  final serverNow = DateTime.tryParse(summary['serverNow']?.toString() ?? '');
  final expiry = DateTime.tryParse(summary['nextGrantExpiry']?.toString() ?? '');
  if (serverNow == null || expiry == null) return null;
  final delay = expiry.difference(serverNow);
  return delay.isNegative ? Duration.zero : delay;
}
