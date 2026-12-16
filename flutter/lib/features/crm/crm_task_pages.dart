import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/company/company_date.dart';
import '../../core/company/company_time.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import '../tasks/presentation/task_display.dart';
import 'crm_access_view.dart';
import 'crm_labels.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

String _timeText(Object? value, CompanyTimeZoneFormatter format) {
  final text = crmText(value);
  final instant = DateTime.tryParse(text);
  return instant == null ? text : format(instant);
}

typedef CompanyTimeZoneFormatter = String Function(DateTime instant);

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
  Widget build(BuildContext context) {
    final zone = ref.watch(companyTimeZoneProvider);
    return PandoraPage(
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
                final due = crmText(task['dueAt']).isNotEmpty
                    ? _timeText(task['dueAt'], zone.formatDateTime)
                    : crmText(task['dueDate']);
                return ListTile(
                  title: Text(crmText(task['title'])),
                  subtitle: Text([crmTaskStateLabel(crmText(task['executionState'])),
                    if (task['overdue'] == true) '已逾期',
                    if (due.isNotEmpty) due].join(' · ')),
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

  String _deadline(Map<String, Object?> data, CompanyTimeZone zone) {
    if (data['allDay'] == true) {
      final end = CompanyDate.tryParse(crmText(data['dueDate']));
      return end == null ? '未设置' : '${end.iso}（全天）';
    }
    final due = DateTime.tryParse(crmText(data['dueAt']));
    return due == null ? '未设置' : zone.formatDateTime(due);
  }

  String _schedule(Map<String, Object?> data, CompanyTimeZone zone) {
    if (data['allDay'] == true) {
      final start = CompanyDate.tryParse(crmText(data['startDate']));
      final end = CompanyDate.tryParse(crmText(data['dueDate']));
      if (start != null && end != null) {
        return start == end ? '${start.iso}（全天）' : '${start.iso} 至 ${end.iso}（全天）';
      }
      return '排期未设置';
    }
    final start = DateTime.tryParse(crmText(data['startAt']));
    final due = DateTime.tryParse(crmText(data['dueAt']));
    if (start == null || due == null) return '排期未设置';
    final startDay = zone.dateOf(start);
    final dueDay = zone.dateOf(due);
    if (startDay == dueDay) {
      return '${startDay.iso} ${zone.formatTime(start)}–${zone.formatTime(due)}';
    }
    return '${startDay.iso} ${zone.formatTime(start)} 至 ${dueDay.iso} ${zone.formatTime(due)}';
  }

  @override
  Widget build(BuildContext context) {
    final zone = ref.watch(companyTimeZoneProvider);
    return PandoraPage(
      title: '客户任务详情', showBack: true,
      child: loading ? const LoadingView()
        : error != null ? ErrorView(error: error!, onRetry: _load)
        : task == null ? const EmptyView(message: '该任务不存在或已无权查看')
        : ListView(padding: const EdgeInsets.all(16), children: [
            TaskDisplayTitle(title: crmText(task!['title'])),
            const SizedBox(height: 8),
            TaskDisplayStatuses(
              done: task!['done'] == true || task!['executionState'] == 'done',
              doing: task!['executionState'] == 'doing',
              priority: crmText(task!['priority']),
              allDay: task!['allDay'] == true,
            ),
            const SizedBox(height: 12),
            TaskDisplayMetaRow(
              label: '截止',
              child: Text(
                task!['overdue'] == true
                    ? '${_deadline(task!, zone)} · 已逾期'
                    : _deadline(task!, zone),
              ),
            ),
            TaskDisplayMetaRow(label: '排期', child: Text(_schedule(task!, zone))),
            TaskDisplayMetaRow(
              label: '负责人',
              child: Text(_assignees(task!)),
            ),
            if (crmText(task!['description']).isNotEmpty)
              TaskDisplayDescription(text: crmText(task!['description'])),
          ]),
    );
  }

  String _assignees(Map<String, Object?> data) {
    final names = (data['assigneeNames'] as List? ?? const [])
        .map(crmText).where((value) => value.isNotEmpty).toList();
    if (names.isEmpty) return '暂无负责人';
    return [for (var i = 0; i < names.length; i++) '${i + 1}. ${names[i]}'].join('\n');
  }
}
