import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_labels.dart';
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
  bool current = false;
  int step = 0;
  String employeeQuery = '';
  String customerQuery = '';
  String currentEmployeeQuery = '';
  String currentCustomerQuery = '';
  Map<String, Object?>? employee;
  Map<String, Object?>? customer;
  String category = 'profile';
  String? sourceKey;
  String? fieldKey;
  String action = 'read';
  DateTime? effective;
  DateTime? expires;

  @override
  void initState() { super.initState(); unawaited(load()); }

  Future<void> load() async {
    try {
      final response = await ref.read(crmApiProvider).get('/grants',
          current ? {'activeOnly': 'true'} : const {});
      if (mounted) setState(() { data = response; error = null; });
    } catch (caught) {
      if (mounted) setState(() => error = caught);
    }
  }

  List<Map<String, Object?>> get employees => crmRows(data?['employees']);
  List<Map<String, Object?>> get customers => crmRows(data?['customers']);
  List<Map<String, Object?>> get sources => crmRows(data?['sources']);
  List<Map<String, Object?>> get items => crmRows(data?['items']);

  List<Map<String, Object?>> get fields => switch (category) {
    'profile' => crmRows(data?['profileFields']),
    'contact' => crmRows(data?['contactFields']),
    'source' => crmRows(crmRows(sources.firstWhere(
        (source) => source['key'] == sourceKey,
        orElse: () => const {})['fields'])),
    _ => const [],
  };

  void startFlow() => setState(() { current = false; step = 1; employee = null; customer = null; });

  Future<void> pickDateTime(bool from) async {
    final now = DateTime.now();
    final initial = (from ? effective : expires) ?? now;
    final date = await showDatePicker(context: context, initialDate: initial,
        firstDate: now.subtract(const Duration(days: 365)), lastDate: now.add(const Duration(days: 3650)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context,
        initialTime: TimeOfDay.fromDateTime(initial));
    if (time == null || !mounted) return;
    final value = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (from) {
        effective = value;
      } else {
        expires = value;
      }
    });
  }

  Future<void> grant() async {
    if (employee == null) return;
    if (category == 'source' && sourceKey == null) {
      setState(() => error = StateError('请选择信息来源'));
      return;
    }
    if (effective != null && expires != null && !expires!.isAfter(effective!)) {
      setState(() => error = StateError('到期时间必须晚于生效时间'));
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final body = <String, Object?>{
        'employeeId': employee!['id'], 'category': category, 'action': action,
        if (customer != null) 'customerId': customer!['id'],
        if (category == 'source' && sourceKey != null) 'sourceKey': sourceKey,
        if (fieldKey != null && category != 'customer_task' && category != 'follow_up')
          'fieldKey': fieldKey,
        if (effective != null) 'effectiveFrom': effective!.toIso8601String(),
        if (expires != null) 'expiresAt': expires!.toIso8601String(),
      };
      final result = await ref.read(crmApiProvider).write('PUT', '/grants', body,
          'crm-grant-${DateTime.now().microsecondsSinceEpoch}');
      if (!mounted) return;
      final warnings = result['warnings'];
      if (warnings is List && warnings.isNotEmpty) {
        showSnack(context, warnings.contains('NAME_READ_REQUIRED')
            ? '进入客户页还需要客户名称查看权' : '修改字段还需要该字段的查看权');
      }
      setState(() { busy = false; step = 0; employee = null; customer = null; });
      ref.invalidate(crmSummaryProvider);
      await load();
      if (mounted) showSnack(context, '授权已保存');
    } catch (caught) {
      if (mounted) setState(() { busy = false; error = caught; });
    }
  }

  Future<void> revoke(String id) async {
    setState(() { busy = true; error = null; });
    try {
      await ref.read(crmApiProvider).write('DELETE', '/grants/$id', const {},
          'crm-revoke-${DateTime.now().microsecondsSinceEpoch}');
      ref.invalidate(crmSummaryProvider);
      await load();
      if (mounted) setState(() => busy = false);
    } catch (caught) {
      if (mounted) setState(() { busy = false; error = caught; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (data == null && error == null) return const LoadingView();
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (error != null) ErrorView(error: error!, onRetry: load),
      if (!current && step == 0) ...[
        FilledButton(onPressed: startFlow, child: const Text('给予授权')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () { setState(() => current = true); load(); },
            child: const Text('当前生效授权')),
      ] else if (!current && step > 0) ...[
        Row(children: [
          IconButton(icon: const Icon(Icons.arrow_back), tooltip: '上一步',
              onPressed: () => setState(() => step--)),
          Text('给予授权 · ${step == 1 ? '选择员工' : step == 2 ? '选择客户' : '选择授权项'}',
              style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          TextButton(onPressed: () => setState(() => step = 0), child: const Text('退出')),
        ]),
        if (step == 1) _employeeStep() else if (step == 2) _customerStep() else _optionsStep(),
      ] else ...[
        Row(children: [
          const Expanded(child: Text('当前生效授权', style: TextStyle(fontWeight: FontWeight.w600))),
          TextButton(onPressed: () { setState(() => current = false); load(); }, child: const Text('返回')),
        ]),
        if (busy) const LinearProgressIndicator(),
        TextField(decoration: const InputDecoration(labelText: '按员工筛选'),
            onChanged: (value) => setState(() => currentEmployeeQuery = value)),
        TextField(decoration: const InputDecoration(labelText: '按客户筛选'),
            onChanged: (value) => setState(() => currentCustomerQuery = value)),
        for (final row in items.where((row) => row['active'] == true &&
            (currentEmployeeQuery.trim().isEmpty || crmText(row['employeeName']).toLowerCase().contains(currentEmployeeQuery.trim().toLowerCase())) &&
            (currentCustomerQuery.trim().isEmpty || crmText(row['customerName']).toLowerCase().contains(currentCustomerQuery.trim().toLowerCase()))))
          ListTile(
            title: Text('${crmText(row['employeeName'])} · ${crmLabel(row['category'])}'),
            subtitle: Text('${crmText(row['customerName']).isEmpty ? '全公司客户' : row['customerName']} · '
                '${crmText(row['fieldKey']).isEmpty ? '整个记录集合' : crmLabel(row['fieldKey'])} · '
                '${crmLabel(row['action'])} · ${crmText(row['effectiveFrom'])} — ${crmText(row['expiresAt']).isEmpty ? '长期' : row['expiresAt']}'),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: '撤销',
                onPressed: busy ? null : () => revoke(crmText(row['id']))),
          ),
        if (items.where((row) => row['active'] == true).isEmpty)
          const EmptyView(message: '暂无当前生效授权'),
      ],
    ]);
  }

  Widget _employeeStep() {
    final query = employeeQuery.trim().toLowerCase();
    final rows = employees.where((row) => query.isEmpty ||
        [row['displayName'], row['departmentName'], row['teamName'], row['positionName']]
            .whereType<Object>().any((value) => value.toString().toLowerCase().contains(query))).toList();
    return Column(children: [
      TextField(decoration: const InputDecoration(labelText: '搜索员工'),
          onChanged: (value) => setState(() => employeeQuery = value)),
      for (final row in rows) ListTile(
        title: Text(crmText(row['displayName'])),
        subtitle: Text([row['departmentName'], row['teamName'], row['positionName']]
            .whereType<Object>().map(crmText).where((value) => value.isNotEmpty).join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() { employee = row; step = 2; }),
      ),
    ]);
  }

  Widget _customerStep() {
    final query = customerQuery.trim().toLowerCase();
    final rows = customers.where((row) => query.isEmpty ||
        crmText(row['name']).toLowerCase().contains(query)).toList();
    return Column(children: [
      TextField(decoration: const InputDecoration(labelText: '搜索客户'),
          onChanged: (value) => setState(() => customerQuery = value)),
      ListTile(title: const Text('全公司客户'), subtitle: const Text('适用于该员工的全部客户'),
          onTap: () => setState(() { customer = null; step = 3; })),
      for (final row in rows) ListTile(
        title: Text(crmText(row['name'])),
        subtitle: Text(crmKindLabel(crmText(row['kind']))),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() { customer = row; step = 3; }),
      ),
    ]);
  }

  Widget _optionsStep() {
    final categories = <String>['profile', 'contact', 'source', 'customer_task', 'follow_up'];
    if (!categories.contains(category)) category = 'profile';
    final actions = category == 'follow_up' ? const ['read', 'create']
        : category == 'customer_task' ? const ['read'] : const ['read'];
    if (!actions.contains(action)) action = 'read';
    return Column(children: [
      ListTile(title: Text('员工：${crmText(employee?['displayName'])}'),
          subtitle: Text('客户：${customer == null ? '全公司客户' : crmText(customer!['name'])}')),
      DropdownButtonFormField<String>(initialValue: category,
          decoration: const InputDecoration(labelText: '授权项'),
          items: [for (final item in categories) DropdownMenuItem(
              value: item, child: Text(crmGrantCategoryLabels[item] ?? item))],
          onChanged: (value) => setState(() { category = value ?? 'profile'; sourceKey = null; fieldKey = null; })),
      if (category == 'source') DropdownButtonFormField<String>(initialValue: sourceKey,
          decoration: const InputDecoration(labelText: '信息来源'),
          items: [for (final source in sources) DropdownMenuItem(
              value: crmText(source['key']), child: Text(crmText(source['name'])))],
          onChanged: (value) => setState(() { sourceKey = value; fieldKey = null; })),
      if (category == 'profile' || category == 'contact' || category == 'source')
        DropdownButtonFormField<String>(initialValue: fieldKey ?? '',
          decoration: const InputDecoration(labelText: '字段（不选表示整个记录集合）'),
          items: [const DropdownMenuItem(value: '', child: Text('整个记录集合')),
            for (final field in fields) DropdownMenuItem(value: crmText(field['key']),
                child: Text(crmLabel(field['label']).isEmpty ? crmText(field['key']) : crmLabel(field['label'])))],
          onChanged: (value) => setState(() => fieldKey = value == null || value.isEmpty ? null : value)),
      DropdownButtonFormField<String>(initialValue: action,
          decoration: const InputDecoration(labelText: '动作'),
          items: [for (final item in actions) DropdownMenuItem(value: item, child: Text(crmGrantActionLabels[item] ?? item))],
          onChanged: (value) => setState(() => action = value ?? 'read')),
      ListTile(title: const Text('生效时间'), subtitle: Text(effective?.toLocal().toString() ?? '立即生效'),
          trailing: TextButton(onPressed: () => pickDateTime(true), child: const Text('选择'))),
      ListTile(title: const Text('到期时间'), subtitle: Text(expires?.toLocal().toString() ?? '长期有效'),
          trailing: TextButton(onPressed: () => pickDateTime(false), child: const Text('选择'))),
      if (category == 'profile' || category == 'contact' || category == 'source')
        const ListTile(dense: true, title: Text('进入客户页还需要客户名称查看权')),
      if (category == 'follow_up')
        const ListTile(dense: true, title: Text('查看与新增跟进日志分别授权')),
      if (busy) const LinearProgressIndicator(),
      FilledButton(onPressed: busy ? null : grant, child: const Text('保存授权')),
    ]);
  }
}
