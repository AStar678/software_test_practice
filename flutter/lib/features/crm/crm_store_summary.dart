import 'crm_providers.dart';

/// Apply both the server's fixed store projection and the current local grant snapshot to it.
/// The server must omit an aggregate whose dependency is missing; intersecting with the local
/// readable fields makes a revoked field disappear immediately, before the next customer refetch.
Map<String, Object?> crmVisibleStoreSummary(
  Map<String, Object?> authority,
  String customerId,
  Map<String, Object?> data,
  DateTime? now,
) {
  final raw = data['storeSummary'];
  final serverFields = data['storeReadableFields'];
  if (raw is! Map || serverFields is! List) return const {};
  final serverReadable = {for (final field in serverFields) field.toString()};
  final localReadable = crmReadableSourceFields(
    authority,
    customerId,
    'store',
    now,
  );
  final allowed = localReadable == null
      ? serverReadable
      : serverReadable.intersection(localReadable);
  final source = Map<String, Object?>.from(raw);
  final result = <String, Object?>{};
  bool has(String field) => allowed.contains(field);
  bool present(String key) => source.containsKey(key);

  if (has('member_expiry')) {
    if (present('memberExpiry')) {
      result['memberExpiry'] = source['memberExpiry'];
    }
    if (present('membershipStatus')) {
      result['membershipStatus'] = source['membershipStatus'];
    }
  }
  if (has('member_note') && present('memberNote')) {
    result['memberNote'] = source['memberNote'];
  }
  if (has('member_saved') && present('memberSaved')) {
    result['memberSaved'] = source['memberSaved'];
  }
  if (has('activity_count') && present('activityCount')) {
    result['activityCount'] = source['activityCount'];
  }
  if (has('no_win_count') && present('noWinCount')) {
    result['noWinCount'] = source['noWinCount'];
  }

  if (has('order_no') && has('pay_status')) {
    if (present('paidOrderCount')) {
      result['paidOrderCount'] = source['paidOrderCount'];
    }
    if (has('paid_amount') && present('paidTotal')) {
      result['paidTotal'] = source['paidTotal'];
    }
  }
  if (has('order_no') && has('ordered_at')) {
    if (present('latestOrderAt')) {
      result['latestOrderAt'] = source['latestOrderAt'];
    }
    final latest = source['latestOrder'];
    if (latest is Map) {
      final latestView = <String, Object?>{};
      if (has('goods_info') && latest.containsKey('goodsInfo')) {
        latestView['goodsInfo'] = latest['goodsInfo'];
      }
      if (has('paid_amount') && latest.containsKey('paidAmount')) {
        latestView['paidAmount'] = latest['paidAmount'];
      }
      if (has('order_status') && latest.containsKey('orderStatus')) {
        latestView['orderStatus'] = latest['orderStatus'];
      }
      if (latestView.isNotEmpty) result['latestOrder'] = latestView;
    }
  }
  return result;
}
