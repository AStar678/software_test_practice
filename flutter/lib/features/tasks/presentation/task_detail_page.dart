import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/router/navigation_targets.dart';
import '../../../core/router/read_context.dart';
import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../comments/presentation/comments_section.dart';
import '../../crm/crm_providers.dart';
import '../../tags/presentation/tag_badge.dart';
import '../../home/presentation/home_providers.dart';
import '../domain/task_record.dart';
import 'task_providers.dart';
import 'task_review.dart';

/// 任务详情：有效版/来源/字段资格；上下文在进入时固定，不能靠嵌套跳转升级。
class TaskDetailPage extends ConsumerStatefulWidget {
  const TaskDetailPage({
    super.key,
    required this.taskId,
    this.readContext = const NormalReadContext(),
  });

  final String taskId;
  final ReadContext readContext;

  @override
  ConsumerState<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends ConsumerState<TaskDetailPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(crmSummaryProvider);
  }

  @override
  Widget build(BuildContext context) {
    final taskId = widget.taskId;
    final readContext = widget.readContext;
    final detail = ref.watch(taskDetailProvider(taskId));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          readContext is NormalReadContext
              ? '任务详情'
              : '任务详情（${readContext.label}）',
        ),
        actions: [
          IconButton(
            tooltip: '刷新任务',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(taskCustomerProjectionProvider(taskId));
              ref.invalidate(taskDetailProvider(taskId));
            },
          ),
        ],
      ),
      body: SafeArea(
        child: detail.when(
          data: (task) => _TaskDetailBody(task: task, readContext: readContext),
          loading: () => const LoadingView(),
          error: (error, _) => ErrorView(
            error: error,
            onRetry: () => ref.invalidate(taskDetailProvider(taskId)),
          ),
        ),
      ),
    );
  }
}

class _TaskDetailBody extends ConsumerStatefulWidget {
  const _TaskDetailBody({required this.task, required this.readContext});

  final TaskRecord task;
  final ReadContext readContext;

  @override
  ConsumerState<_TaskDetailBody> createState() => _TaskDetailBodyState();
}

class _TaskDetailBodyState extends ConsumerState<_TaskDetailBody> {
  TaskRecord? _lastCustomerProjection;

  @override
  void didUpdateWidget(covariant _TaskDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.id != widget.task.id) _lastCustomerProjection = null;
  }

  /// 5 秒权限轮询会重取客户关联；后台重投影期间保留上一次结果，
  /// 只有权限明确收回、或任务本身解绑客户时才撤下关联客户。
  TaskRecord? _visibleCustomer(
      AsyncValue<TaskRecord?>? projection, Map<String, Object?>? authority) {
    if (projection == null) {
      _lastCustomerProjection = null;
      return null;
    }
    if (authority != null && authority['entryVisible'] != true) {
      _lastCustomerProjection = null;
      return null;
    }
    final value = projection.value;
    if (value != null) _lastCustomerProjection = value;
    return _lastCustomerProjection;
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final readContext = widget.readContext;
    final zone = ref.watch(companyTimeZoneProvider);
    final projection = task.customerId == null ? null
        : ref.watch(taskCustomerProjectionProvider(task.id));
    final authority = task.customerId == null
        ? null
        : ref.watch(crmSummaryProvider).value;
    final customer = _visibleCustomer(projection, authority);
    final me = ref.watch(currentUserProvider);
    final isAssignee = me != null && task.assigneeIds.contains(me.id);
    final overdue =
        !task.done &&
        task.dueAt != null &&
        task.dueAt!.isBefore(DateTime.now().toUtc());
    final canWrite = readContext.businessWritesAllowed;
    final participantById = {
      for (final person in task.participants) person.id: person.displayName,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (readContext is! NormalReadContext)
          _ReadOnlyBanner(context: readContext),
        if (task.frozen && !task.pending)
          const _NoticeBanner(
            icon: Icons.pause_circle_outline,
            text: '任务当前处于冻结状态。',
            color: PandoraColors.pending,
          ),
        Text(
          task.title,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        if (customer?.customerId != null && customer?.customerName != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.storefront_outlined),
            title: Text(customer!.customerName!),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/business/customers/${customer.customerId}'),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            StatusBadge(
              label: task.done ? '已完成' : (task.doing ? '进行中' : '待开始'),
              color: task.done
                  ? PandoraColors.completed
                  : (task.doing ? PandoraColors.open : PandoraColors.muted),
            ),
            if (task.pending)
              StatusBadge(
                label: '待审核',
                color: PandoraColors.pending,
                icon: Icons.hourglass_top,
              ),
            StatusBadge(
              label: PandoraColors.priorityLabel(task.priority),
              color: PandoraColors.priority(task.priority),
            ),
            if (task.allDay)
              const StatusBadge(
                label: '全天',
                color: PandoraColors.muted,
                icon: Icons.wb_sunny_outlined,
              ),
            if (task.executionRound > 1)
              StatusBadge(
                label: '第 ${task.executionRound} 轮',
                color: PandoraColors.open,
              ),
          ],
        ),
        const SizedBox(height: 12),
        _MetaRow(
          label: '截止',
          child: Text(
            overdue
                ? '${task.deadlineText(zone)} · 已逾期'
                : task.deadlineText(zone),
            style: overdue
                ? const TextStyle(color: PandoraColors.overdue)
                : null,
          ),
        ),
        _MetaRow(label: '排期', child: Text(task.scheduleText(zone))),
        _MetaRow(
          label: '负责人',
          child: Text(
            task.assigneeIds.isEmpty
                ? '暂无负责人'
                : [
                    for (var index = 0; index < task.assigneeIds.length; index++)
                      '${index + 1}. ${participantById[task.assigneeIds[index]] ?? task.assigneeIds[index]}',
                  ].join('\n'),
          ),
        ),
        // Original creator and current manager are separate facts after a takeover, so both are
        // labelled even when the same person holds them or matches an assignee.
        _MetaRow(
          label: '当前管理人',
          child: Text(
            task.businessOwnerId == null
                ? '未知'
                : participantById[task.businessOwnerId] ?? '未知',
          ),
        ),
        if (task.tags.isNotEmpty)
          _MetaRow(
            label: '标签',
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in task.tags)
                  TagBadge(tag: tag),
              ],
            ),
          ),
        _MetaRow(
          label: '原创建人',
          child: Text(
            '${participantById[task.originalCreatorId] ?? '未知'}'
            '${task.createdAt == null ? '' : ' · ${zone.formatDateTime(task.createdAt!)}'}',
            style: const TextStyle(color: PandoraColors.muted),
          ),
        ),
        if (task.description.isNotEmpty)
          _Section(title: '说明', child: Text(task.description)),
        if (task.progressNote.isNotEmpty)
          _Section(title: '当前进展', child: Text(task.progressNote)),
        if (task.parentTaskId != null)
          _Section(
            title: '父任务',
            child: task.parentUnavailable
                ? const Text('原父任务不可见，关系保留')
                : InkWell(
                    onTap: () => context.push(
                      NavigationTargets.task(readContext, task.parentTaskId!),
                    ),
                    child: const Text(
                      '打开父任务',
                      style: TextStyle(color: PandoraColors.brand),
                    ),
                  ),
          ),
        const SizedBox(height: 8),
        if (canWrite) ...[
          if (task.editableFields.isNotEmpty && !task.frozen)
            FilledButton.icon(
              onPressed: () => context.push(AppRoutes.taskEdit(task.id)),
              icon: const Icon(Icons.edit_outlined),
              label: Text(
                task.editableFields.every(_isScheduleField) ? '调整排期' : '编辑任务',
              ),
            ),
          if (isAssignee && !task.done && !task.frozen) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _submitProgress(context, ref),
                    icon: const Icon(Icons.notes),
                    label: const Text('提交进展'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _submitCompletion(context, ref),
                    icon: const Icon(Icons.task_alt),
                    label: const Text('提交完成'),
                  ),
                ),
              ],
            ),
          ],
          if (task.pending && task.pendingRequestId != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () =>
                  context.push(AppRoutes.approval(task.pendingRequestId!)),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('查看当前申请'),
            ),
          ],
          if (task.done &&
              me?.id != null &&
              task.businessOwnerId == me!.id &&
              !task.pending &&
              !task.frozen) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => context.push(AppRoutes.taskReopen(task.id)),
              icon: const Icon(Icons.restart_alt),
              label: const Text('重开任务'),
            ),
          ],
          if (task.canTablePin) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _toggleTablePin(context, ref, task),
              icon: Icon(
                task.tablePinned ? Icons.push_pin : Icons.push_pin_outlined,
              ),
              label: Text(task.tablePinned ? '取消表单置顶' : '置顶到表单'),
            ),
          ],
          if (me != null &&
              task.published &&
              (me.id == task.businessOwnerId ||
                  me.id == task.originalCreatorId)) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: PandoraColors.overdue,
              ),
              onPressed: () => _confirmDeleteTask(context, ref, task),
              icon: const Icon(Icons.delete_outline),
              label: const Text('删除任务'),
            ),
          ],
        ] else
          const Text(
            '当前为只读浏览，业务操作请回到本人正常入口办理。',
            style: TextStyle(color: PandoraColors.muted),
          ),
        if (readContext.commentsAllowed) ...[
          const Divider(height: 32),
          CommentsSection(objectType: 'task', objectId: task.id),
        ],
      ],
    );
  }

  static bool _isScheduleField(String field) => const {
    'allDay',
    'startAt',
    'dueAt',
    'startDate',
    'dueDate',
  }.contains(field);

  Future<void> _toggleTablePin(
    BuildContext context,
    WidgetRef ref,
    TaskRecord task,
  ) async {
    final keys = ref.read(operationKeysProvider);
    final scope = 'table-pin:${task.id}';
    final key = keys.keyFor(
      scope: scope,
      method: task.tablePinned ? 'DELETE' : 'PUT',
      path: '/tasks/${task.id}/table-pin',
      body: const {},
    );
    try {
      await ref
          .read(tasksApiProvider)
          .setTablePin(
            taskId: task.id,
            pinned: !task.tablePinned,
            idempotencyKey: key,
          );
      keys.complete(scope);
      if (!context.mounted) return;
      ref.read(taskTableRevisionProvider.notifier).markChanged();
      ref.invalidate(taskDetailProvider(task.id));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessageFor(error))));
    }
  }

  Future<void> _confirmDeleteTask(
    BuildContext context,
    WidgetRef ref,
    TaskRecord task,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除任务？'),
        content: const Text('任务会从日历、看板和候选中消失；通知、申请、评论和日志仍会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: PandoraColors.overdue,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final keys = ref.read(operationKeysProvider);
    final scope = 'task-delete:${task.id}';
    final key = keys.keyFor(
      scope: scope,
      method: 'DELETE',
      path: '/tasks/${task.id}',
      body: const {},
    );
    try {
      await ref
          .read(tasksApiProvider)
          .delete(
            id: task.id,
            rowVersion: task.rowVersion,
            idempotencyKey: key,
          );
      keys.complete(scope);
      if (!context.mounted) return;
      ref.read(taskTableRevisionProvider.notifier).markChanged();
      ref.invalidate(taskDetailProvider(task.id));
      ref.invalidate(homeDataProvider);
      if (context.mounted) {
        showSnack(context, '任务已删除');
        context.pop(true);
      }
    } catch (error) {
      if (!context.mounted) return;
      showErrorSnack(context, error);
    }
  }

  Future<void> _submitProgress(BuildContext context, WidgetRef ref) =>
      _submitNote(context, ref, 'progress');

  Future<void> _submitCompletion(BuildContext context, WidgetRef ref) =>
      _submitNote(context, ref, 'complete');

  Future<void> _submitNote(
    BuildContext context,
    WidgetRef ref,
    String command,
  ) async {
    final task = widget.task;
    final epoch = ref.read(accountEpochProvider);
    final message = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TaskNoteDialog(
        taskId: task.id,
        rowVersion: task.rowVersion,
        command: command,
      ),
    );
    if (!context.mounted ||
        epoch != ref.read(accountEpochProvider) ||
        message == null) {
      return;
    }
    ref.read(taskTableRevisionProvider.notifier).markChanged();
    ref.invalidate(taskDetailProvider(task.id));
    ref.invalidate(homeDataProvider);
    showSnack(context, message);
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: PandoraColors.muted),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: PandoraColors.muted),
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyBanner extends StatelessWidget {
  const _ReadOnlyBanner({required this.context});

  final ReadContext context;

  @override
  Widget build(BuildContext widgetContext) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PandoraColors.petal,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.visibility_outlined,
            size: 18,
            color: PandoraColors.brand,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context is HistoryNotificationReadContext
                  ? '历史消息中的只读任务摘要，不提供评论与业务操作。'
                  : '通过${context.label}浏览，业务操作只读。',
              style: Theme.of(widgetContext).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
