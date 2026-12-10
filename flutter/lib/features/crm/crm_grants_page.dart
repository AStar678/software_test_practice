import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

class CrmGrantsView extends ConsumerStatefulWidget {
  const CrmGrantsView({super.key});
  @override
  ConsumerState<CrmGrantsView> createState() => _CrmGrantsViewState();
}

class _CrmGrantsViewState extends ConsumerState<CrmGrantsView> {
  Map<String, Object?>? data;
  Object? error;
  bool busy = false;
  int generation = 0;
  String? employeeId;
  String? customerId;
  String category = 'profile';
  String? sourceKey;
  String? fieldKey;
  String action = 'read';
  final effective = TextEditingController();
  final expires = TextEditingController();
  @override
  void initState() { super.initState(); unawaited(load()); }
  @override
  void dispose() { generation++; effective.dispose(); expires.dispose(); super.dispose(); }

  Future<void> load() async {
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    try {
      final response = await ref.read(crmApiProvider).get('/grants');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        data = response;
        final employees = crmRows(response['employees']);
        employeeId ??= employees.isEmpty ? null : crmText(employees.first['id']);
        error = null;
      });
    } catch (caught) {
      if (mounted && ticket == generation) setState(() => error = caught);
    }
  }

  List<Map<String, Object?>> get fields {
    final current = data;
    if (current == null) return const [];
    return switch (category) {
      'profile' => crmRows(current['profileFields']),
      'contact' => crmRows(current['contactFields']),
      'source' => crmRows(crmRows(current['sources']).firstWhere(
          (source) => source['sourceKey'] == sourceKey || source['key'] == sourceKey,
          orElse: () => const {})['fields']),
      _ => const [],
    };
  }

  Future<void> grant() async {
    if (employeeId == null) return;
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; });
    try {
      final body = <String, Object?>{
        'employeeId': employeeId, 'category': category, 'action': action,
        if (category != 'report' && customerId != null) 'customerId': customerId,
        if (category == 'source' && sourceKey != null) 'sourceKey': sourceKey,
        if (fieldKey != null && category != 'report' && category != 'task_link')
          'fieldKey': fieldKey,
        if (effective.text.trim().isNotEmpty) 'effectiveFrom': effective.text.trim(),
        if (expires.text.trim().isNotEmpty) 'expiresAt': expires.text.trim(),
      };
      final result = await ref.read(crmApiProvider).write('PUT', '/grants', body,
          'crm-grant-${DateTime.now().microsecondsSinceEpoch}');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      final warnings = result['warnings'];
      if (warnings is List && warnings.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
            warnings.contains('NAME_READ_REQUIRED')
                ? '进入客户页还需要客户名称查看权' : '修改字段还需要该字段的查看权')));
      }
      setState(() => busy = false);
      ref.invalidate(crmSummaryProvider);
      await load();
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  Future<void> revoke(String id) async {
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; });
    try {
      await ref.read(crmApiProvider).write('DELETE', '/grants/$id', const {},
          'crm-revoke-${DateTime.now().microsecondsSinceEpoch}');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() => busy = false);
      ref.invalidate(crmSummaryProvider);
      await load();
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = data;
    if (current == null && error == null) return const LoadingView();
    final employees = crmRows(current?['employees']);
    final customers = crmRows(current?['customers']);
    final sources = crmRows(current?['sources']);
    final grants = crmRows(current?['items']).where((row) =>
        row['employeeId'] == employeeId &&
        (customerId == null || row['customerId'] == customerId || row['allCustomers'] == true)).toList();
    final actions = category == 'report' ? const ['read']
        : category == 'task_link' ? const ['read', 'create', 'delete']
        : fieldKey != null ? const ['read', 'create', 'update']
        : const ['read', 'create', 'update', 'delete'];
    if (!actions.contains(action)) action = 'read';
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (error != null) ErrorView(error: error!, onRetry: load),
      const Text('员工 → 客户 → 资料类别 → 字段'),
      DropdownButtonFormField<String>(key: ValueKey('employee:$employeeId'), initialValue: employeeId,
          decoration: const InputDecoration(labelText: '员工'),
          items: [for (final row in employees) DropdownMenuItem(
            value: crmText(row['id']), child: Text(crmText(row['displayName'])))],
          onChanged: (value) => setState(() => employeeId = value)),
      DropdownButtonFormField<String>(key: ValueKey('customer:$customerId'), initialValue: customerId ?? '',
          decoration: const InputDecoration(labelText: '客户范围'),
          items: [const DropdownMenuItem(value: '', child: Text('全公司客户')),
            for (final row in customers) DropdownMenuItem(value: crmText(row['id']),
              child: Text(crmText(row['name'])))],
          onChanged: (value) => setState(() => customerId = value?.isEmpty == true ? null : value)),
      DropdownButtonFormField<String>(key: ValueKey('category:$category'), initialValue: category,
          decoration: const InputDecoration(labelText: '资料类别'),
          items: const [
            DropdownMenuItem(value: 'profile', child: Text('基础资料')),
            DropdownMenuItem(value: 'contact', child: Text('联系人')),
            DropdownMenuItem(value: 'source', child: Text('信息卡')),
            DropdownMenuItem(value: 'task_link', child: Text('客户任务关联')),
            DropdownMenuItem(value: 'report', child: Text('客户报表')),
          ],
          onChanged: (value) => setState(() { category = value ?? 'profile';
            sourceKey = null; fieldKey = null; action = 'read'; })),
      if (category == 'source') DropdownButtonFormField<String>(key: ValueKey('source:$sourceKey'), initialValue: sourceKey,
          decoration: const InputDecoration(labelText: '信息来源'),
          items: [for (final row in sources) DropdownMenuItem(
            value: crmText(row['key']), child: Text(crmText(row['name'])))],
          onChanged: (value) => setState(() { sourceKey = value; fieldKey = null; })),
      if (category == 'profile' || category == 'contact' || category == 'source')
        DropdownButtonFormField<String>(key: ValueKey('field:$category:$sourceKey:$fieldKey'), initialValue: fieldKey ?? '',
          decoration: const InputDecoration(labelText: '字段或记录集合'),
          items: [const DropdownMenuItem(value: '', child: Text('整个记录集合')),
            for (final row in fields) DropdownMenuItem(value: crmText(row['key']),
                child: Text(crmText(row['label']).isEmpty
                    ? crmText(row['key']) : crmText(row['label'])))],
          onChanged: (value) => setState(() => fieldKey = value?.isEmpty == true ? null : value)),
      DropdownButtonFormField<String>(key: ValueKey('action:$category:$fieldKey:$action'), initialValue: action,
          decoration: const InputDecoration(labelText: '动作'),
          items: [for (final item in actions) DropdownMenuItem(value: item,
              child: Text({'read':'查看','create':'新增','update':'修改','delete':'删除'}[item]!))],
          onChanged: (value) => setState(() => action = value ?? 'read')),
      TextField(controller: effective, decoration: const InputDecoration(
          labelText: '生效时间（ISO 8601，留空立即生效）')),
      TextField(controller: expires, decoration: const InputDecoration(
          labelText: '到期时间（ISO 8601，留空长期有效）')),
      const Text('查看客户详情需要客户名称查看权；修改字段还需要同字段查看权。'),
      FilledButton(onPressed: busy ? null : grant, child: const Text('保存授权')),
      if (busy) const LinearProgressIndicator(),
      const Divider(),
      const Text('当前授权'),
      for (final row in grants) ListTile(
        title: Text('${row['employeeName']} · ${row['category']} · ${row['fieldKey']} · ${row['action']}'),
        subtitle: Text('${row['customerName'] ?? '全部客户'} · ${row['effectiveFrom']} — ${row['expiresAt'] ?? '长期'}'),
        trailing: IconButton(icon: const Icon(Icons.delete_outline),
            onPressed: busy ? null : () => revoke(crmText(row['id']))),
      ),
    ]);
  }
}
