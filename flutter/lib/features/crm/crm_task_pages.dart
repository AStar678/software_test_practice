import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_labels.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

class CrmCustomerTasksPage extends ConsumerStatefulWidget {
  const CrmCustomerTasksPage({super.key, required this.customerId});
  final String customerId;

  @override
  ConsumerState<CrmCustomerTasksPage> createState() => _CrmCustomerTasksPageState();
}

class _CrmCustomerTasksPageState extends ConsumerState<CrmCustomerTasksPage> {
  String status = 'all';
  List<Map<String, Object?>> rows = const [];
  bool loading = true;
  Object? error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final page = await ref.read(crmApiProvider).get(
          '/customers/${widget.customerId}/tasks', {'status': status, 'limit': 200});
      if (!mounted) return;
      setState(() { rows = crmRows(page['items']); loading = false; });
    } catch (caught) {
      if (mounted) setState(() { error = caught; loading = false; rows = const []; });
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
      Expanded(child: loading ? const LoadingView(label: '正在读取客户任务')
        : error != null ? ErrorView(error: error!, onRetry: _load)
        : rows.isEmpty ? const EmptyView(message: '暂无客户任务')
        : RefreshIndicator(onRefresh: _load, child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final task = rows[index];
              return ListTile(
                title: Text(crmText(task['title'])),
                subtitle: Text([crmTaskStateLabel(crmText(task['executionState'])),
                  if (task['overdue'] == true) '已逾期',
                  if (crmText(task['dueAt']).isNotEmpty) crmText(task['dueAt'])].join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/business/customers/${widget.customerId}/tasks/${Uri.encodeComponent(crmText(task['taskId']))}'),
              );
            },
          ))),
    ]),
  );
}

class CrmCustomerTaskDetailPage extends ConsumerStatefulWidget {
  const CrmCustomerTaskDetailPage({super.key, required this.customerId, required this.taskId});
  final String customerId;
  final String taskId;

  @override
  ConsumerState<CrmCustomerTaskDetailPage> createState() => _CrmCustomerTaskDetailPageState();
}

class _CrmCustomerTaskDetailPageState extends ConsumerState<CrmCustomerTaskDetailPage> {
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
          const SizedBox(height: 12),
          _field('状态', crmTaskStateLabel(crmText(task!['executionState']))),
          _field('优先级', crmLabel(task!['priority'])),
          if (crmText(task!['startDate']).isNotEmpty) _field('开始日期', crmText(task!['startDate'])),
          if (crmText(task!['dueDate']).isNotEmpty) _field('截止日期', crmText(task!['dueDate'])),
          if (crmText(task!['startAt']).isNotEmpty) _field('开始时间', crmText(task!['startAt'])),
          if (crmText(task!['dueAt']).isNotEmpty) _field('截止时间', crmText(task!['dueAt'])),
          _field('负责人', (task!['assigneeIds'] as List?)?.map(crmText).where((value) => value.isNotEmpty).join('、') ?? '—'),
          if (task!['overdue'] == true) _field('状态提示', '已逾期'),
        ]),
  );

  Widget _field(String label, String value) => ListTile(dense: true, title: Text(label), subtitle: Text(value));
}
