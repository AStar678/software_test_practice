import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/business_api.dart';
import '../domain/business_permissions.dart';

final businessApiProvider = Provider<BusinessApi>((ref) {
  return BusinessApi(ref.watch(apiClientProvider));
});

/// Server authority, invalidated on account switch and explicit workspace refresh.
final businessPermissionsProvider =
    FutureProvider.autoDispose<BusinessPermissions>((ref) async {
  ref.watch(accountEpochProvider);
  try {
    return BusinessPermissions.fromJson(
      await ref.watch(businessApiProvider).permissions(),
    );
  } catch (_) {
    return const BusinessPermissions(
      founder: false,
      entryVisible: false,
      grants: {},
    );
  }
});
