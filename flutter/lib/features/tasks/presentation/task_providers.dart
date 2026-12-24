import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../approvals/data/approvals_api.dart';
import '../../crm/crm_providers.dart';
import '../data/tasks_api.dart';
import '../domain/task_record.dart';

final tasksApiProvider = Provider<TasksApi>((ref) {
  return TasksApi(client: ref.watch(apiClientProvider));
});

final approvalsApiProvider = Provider<ApprovalsApi>((ref) {
  return ApprovalsApi(client: ref.watch(apiClientProvider));
});

final taskTableRevisionProvider =
    NotifierProvider<TaskTableRevision, int>(TaskTableRevision.new);

class TaskTableRevision extends Notifier<int> {
  @override
  int build() => 0;

  void markChanged() => state++;
}

/// 任务详情按 ID 缓存；写后显式失效再重取，不用本地猜测拼造最终状态。
final taskDetailProvider = FutureProvider.autoDispose.family<TaskRecord, String>((ref, id) async {
  ref.watch(accountEpochProvider);
  return ref.watch(tasksApiProvider).detail(id, isCurrent: () => ref.mounted);
}, retry: (_, _) => null);

final taskTagsProvider = FutureProvider<List<TaskTag>>((ref) async {
  ref.watch(accountEpochProvider);
  return ref.watch(tasksApiProvider).tags();
});

final taskCustomerProjectionProvider = FutureProvider.autoDispose
    .family<TaskRecord?, String>((ref, id) async {
  final summary = ref.watch(crmSummaryViewProvider);
  if (summary.isLoading || summary.asData?.value['entryVisible'] != true) return null;
  return ref.watch(tasksApiProvider).detail(id, isCurrent: () => false);
}, retry: (_, _) => null);
