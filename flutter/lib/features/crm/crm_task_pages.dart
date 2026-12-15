import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_access_view.dart';
import 'crm_labels.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

class CrmCustomerTasksPage extends StatelessWidget {
  const CrmCustomerTasksPage({super.key, required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context) => CrmAccessView(
    access: (customerId: customerId, category: 'customer_task', action: 'read'),
    title: '客户任务', child: _TaskList(customerId: customerId),
  );
}

class _TaskList extends ConsumerStatefulWidget {
  const _TaskList({required this.customerId});
  final String customerId;

  @override
  ConsumerState<_TaskList> createState() => _TaskListState();
}

class _TaskListState extends ConsumerState<_TaskList> {
  String status = 'all';
  List<Map<String, Object?>> rows = const [];
  bool loading = true;
  Object? error;
  int? nextOffset;
  int request = 0;

  bool get canRead => ref.read(crmAccessProvider(
      (customerId: widget.customerId, category: 'customer_task', action: 'read')));

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load({bool more = false}) async {
    if (!canRead || (more && (loading || nextOffset == null))) return;
    final offset = more ? nextOffset! : 0;
    final current = ++request;
    setState(() {
      loading = true;
      error = null;
      if (!more) {
        rows = const [];
        nextOffset = null;
      }
    });
    try {
      final page = await ref.read(crmApiProvider).get(
          '/customers/${widget.customerId}/tasks', {'status': status, 'limit': 50, 'offset': offset});
      if (!mounted || current != request || !canRead) return;
      setState(() {
        rows = [...rows, ...crmRows(page['items'])];
        nextOffset = (page['nextOffset'] as num?)?.toInt();
        loading = false;
      });
    } catch (caught) {
      if (mounted && current == request && canRead) {
        setState(() { error = caught; loading = false; rows = const []; nextOffset = null; });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PandoraPage(
    title: '客户任务',
    showBack: true,
    child: Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, children: [
        for (final item in const [('all', '全部'), ('open', '未完成'), ('done', '已完成'), ('overdue', '逾期')])
          ChoiceChip(label: Text(item.$2), selected: status == item.$1,
            onSelected: (_) { setState(() => status = item.$1); _load(); }),
      ])),
      Expanded(child: loading && rows.isEmpty ? const LoadingView(label: '正在读取客户任务')
        : error != null ? ErrorView(error: error!, onRetry: _load)
        : rows.isEmpty ? const EmptyView(message: '暂无客户任务')
        : RefreshIndicator(onRefresh: _load, child: ListView.separated(
            itemCount: rows.length + (nextOffset == null ? 0 : 1),
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              if (index == rows.length) {
                return TextButton(onPressed: loading ? null : () => _load(more: true),
                    child: const Text('加载更多'));
              }
              final task = rows[index];
              return ListTile(
                title: Text(crmText(task['title'])),
                subtitle: Text([crmTaskStateLabel(crmText(task['executionState'])),
                  if (task['overdue'] == true) '已逾期',
                  if (crmText(task['dueAt']).isNotEmpty) crmText(task['dueAt'])].join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await context.push('/business/customers/${widget.customerId}/tasks/${Uri.encodeComponent(crmText(task['taskId']))}');
                  if (mounted) ref.invalidate(crmSummaryProvider);
                },
              );
            },
          ))),
    ]),
  );
}

class CrmCustomerTaskDetailPage extends StatelessWidget {
  const CrmCustomerTaskDetailPage({super.key, required this.customerId, required this.taskId});
  final String customerId;
  final String taskId;

  @override
  Widget build(BuildContext context) => CrmAccessView(
    access: (customerId: customerId, category: 'customer_task', action: 'read'),
    title: '客户任务详情', child: _TaskDetail(key: ValueKey(taskId), customerId: customerId, taskId: taskId),
  );
}

class _TaskDetail extends ConsumerStatefulWidget {
  const _TaskDetail({super.key, required this.customerId, required this.taskId});
  final String customerId;
  final String taskId;

  @override
  ConsumerState<_TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends ConsumerState<_TaskDetail> {
  Map<String, Object?>? task;
  Object? error;
  bool loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final data = await ref.read(crmApiProvider).get(
          '/customers/${widget.customerId}/tasks/${Uri.encodeComponent(widget.taskId)}');
      if (mounted) setState(() { task = data; loading = false; });
    } catch (caught) {
      if (mounted) setState(() { error = caught; loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) => PandoraPage(
    title: '客户任务详情', showBack: true,
    child: loading ? const LoadingView()
      : error != null ? ErrorView(error: error!, onRetry: _load)
      : task == null ? const EmptyView(message: '该任务不存在或已无权查看')
      : ListView(padding: const EdgeInsets.all(16), children: [
          Text(crmText(task!['title']), style: Theme.of(context).textTheme.titleLarge),
          if (crmText(task!['description']).isNotEmpty) _field('正文', crmText(task!['description'])),
          const SizedBox(height: 12),
          _field('状态', crmTaskStateLabel(crmText(task!['executionState']))),
          _field('优先级', crmLabel(task!['priority'])),
          if (crmText(task!['startDate']).isNotEmpty) _field('开始日期', crmText(task!['startDate'])),
          if (crmText(task!['dueDate']).isNotEmpty) _field('截止日期', crmText(task!['dueDate'])),
          if (crmText(task!['startAt']).isNotEmpty) _field('开始时间', crmText(task!['startAt'])),
          if (crmText(task!['dueAt']).isNotEmpty) _field('截止时间', crmText(task!['dueAt'])),
          _field('负责人', (task!['assigneeNames'] as List?)?.map(crmText).where((value) => value.isNotEmpty).join('、') ?? '—'),
          if (task!['overdue'] == true) _field('状态提示', '已逾期'),
        ]),
  );

  Widget _field(String label, String value) => ListTile(dense: true, title: Text(label), subtitle: Text(value));
}
