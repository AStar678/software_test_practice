import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

final crmWorkbookPickerProvider = Provider<Future<({String name, List<int> bytes})?> Function()>((ref) {
  return () async {
    final selection = await FilePicker.pickFiles(
      type: FileType.custom, allowedExtensions: const ['xlsx', 'xls'],
    );
    if (selection.isEmpty) return null;
    final file = selection.first;
    return (name: file.name, bytes: await file.readAsBytes());
  };
});

class CrmImportView extends ConsumerStatefulWidget {
  const CrmImportView({super.key});
  @override
  ConsumerState<CrmImportView> createState() => _CrmImportViewState();
}

class _CrmImportViewState extends ConsumerState<CrmImportView> {
  List<Map<String, Object?>> sources = const [];
  List<Map<String, Object?>> customers = const [];
  String? sourceKey;
  ({String name, List<int> bytes})? file;
  String? sheet;
  List<String> sheets = const [];
  Map<String, Object?>? batch;
  Object? error;
  bool busy = false;
  int generation = 0;
  @override
  void initState() { super.initState(); unawaited(loadSources()); }
  @override
  void dispose() { generation++; super.dispose(); }

  Future<void> loadSources() async {
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    try {
      final results = await Future.wait([
        ref.read(crmApiProvider).get('/source-templates'),
        ref.read(crmApiProvider).get('/grants'),
      ]);
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        sources = crmRows(results[0]['items']).where((row) => row['active'] == true).toList();
        customers = crmRows(results[1]['customers']);
        sourceKey ??= sources.isEmpty ? null : crmText(sources.first['key']);
      });
    } catch (caught) {
      if (mounted && ticket == generation) setState(() => error = caught);
    }
  }

  Future<void> chooseFile() async {
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; });
    try {
      final picked = await ref.read(crmWorkbookPickerProvider)();
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      if (picked == null) {
        setState(() => busy = false);
        return;
      }
      setState(() { file = picked; sheet = null; sheets = const []; batch = null; });
      final inspected = await ref.read(crmApiProvider).upload(
          '/imports/workbook', picked.name, picked.bytes, const {});
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      final names = crmRows(inspected['sheets']).map((row) => crmText(row['name'])).toList();
      setState(() { sheets = names; sheet = names.isEmpty ? null : names.first; busy = false; });
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  Future<void> preview() async {
    final selected = file;
    if (selected == null || sourceKey == null || sheet == null) return;
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; batch = null; });
    try {
      final result = await ref.read(crmApiProvider).upload('/imports',
          selected.name, selected.bytes, {'sourceKey': sourceKey!, 'sheet': sheet!},
          key: 'crm-preview-${DateTime.now().microsecondsSinceEpoch}');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() { batch = result; busy = false; });
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  Future<void> resolve(Map<String, Object?> row) async {
    final current = batch;
    if (current == null) return;
    final rowNo = row['rowNo'];
    final value = await showDialog<Map<String, Object?>>(
      context: context, builder: (dialogContext) {
        String? selectedCustomer;
        String? kind;
        final field = TextEditingController();
        final replacement = TextEditingController();
        return StatefulBuilder(builder: (context, update) => AlertDialog(
          title: Text('处理第 $rowNo 行'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
            children: [
              Text('原行：${crmText(row['message'])}'),
              DropdownButtonFormField<String>(initialValue: selectedCustomer ?? '',
                decoration: const InputDecoration(labelText: '匹配客户'),
                items: [const DropdownMenuItem(value: '', child: Text('保持预览匹配')),
                  for (final customer in customers) DropdownMenuItem(
                    value: crmText(customer['id']), child: Text(crmText(customer['name'])))],
                onChanged: (value) => update(() => selectedCustomer = value?.isEmpty == true ? null : value)),
              DropdownButtonFormField<String>(initialValue: kind ?? '',
                  decoration: const InputDecoration(labelText: '新客户类型'),
                  items: const [DropdownMenuItem(value: '', child: Text('保持来源默认')),
                    DropdownMenuItem(value: 'personal', child: Text('个人客户')),
                    DropdownMenuItem(value: 'company', child: Text('企业客户'))],
                  onChanged: (value) => update(() => kind = value?.isEmpty == true ? null : value)),
              TextField(controller: field, decoration: const InputDecoration(labelText: '修正字段键（可留空）')),
              TextField(controller: replacement, decoration: const InputDecoration(labelText: '修正值')),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, {
              'rowNo': rowNo,
              'newCustomerKind': ?kind,
              if (selectedCustomer?.trim().isNotEmpty == true) 'customerId': selectedCustomer!.trim(),
              if (field.text.trim().isNotEmpty) 'fields': {field.text.trim(): replacement.text},
            }), child: const Text('应用')),
          ],
        ));
      });
    if (value == null || !mounted) return;
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; });
    try {
      final updated = await ref.read(crmApiProvider).write('PUT',
          '/imports/${current['id']}/resolutions', {'resolutions': [value]},
          'crm-resolve-${DateTime.now().microsecondsSinceEpoch}',
          version: (current['rowVersion'] as num).toInt());
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() { batch = updated; busy = false; });
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  Future<void> confirm() async {
    final current = batch;
    if (current == null || current['confirmable'] != true) return;
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; });
    try {
      final confirmed = await ref.read(crmApiProvider).write('POST',
          '/imports/${current['id']}/confirm', const {},
          'crm-confirm-${current['id']}',
          version: (current['rowVersion'] as num).toInt());
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() => batch = {...current, ...confirmed, 'confirmable': false});
      ref.invalidate(crmSummaryProvider);
      final saved = await ref.read(crmApiProvider).get('/imports/${current['id']}');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() { batch = saved; busy = false; });
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = batch;
    final failure = crmMap(current?['error']);
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (error != null) ErrorView(error: error!, onRetry: loadSources),
      DropdownButtonFormField<String>(initialValue: sourceKey,
        decoration: const InputDecoration(labelText: '信息来源'),
        items: [for (final row in sources) DropdownMenuItem(
          value: crmText(row['key']), child: Text(crmText(row['name'])))],
        onChanged: busy ? null : (value) => setState(() { sourceKey = value; batch = null; })),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: busy ? null : chooseFile,
          icon: const Icon(Icons.attach_file), label: Text(file?.name ?? '选择 Excel 文件')),
      if (sheets.isNotEmpty) DropdownButtonFormField<String>(initialValue: sheet,
          decoration: const InputDecoration(labelText: '工作表'),
          items: [for (final name in sheets) DropdownMenuItem(value: name, child: Text(name))],
          onChanged: busy ? null : (value) => setState(() { sheet = value; batch = null; })),
      FilledButton(onPressed: busy ? null : preview, child: const Text('预览导入')),
      if (busy) const LinearProgressIndicator(),
      if (current != null) ...[
        ListTile(title: Text('批次 ${current['status']}'),
            subtitle: Text('到期时间 ${crmText(current['expiresAt'])}')),
        if (failure.isNotEmpty) ListTile(
          title: Text(crmText(failure['message'])),
          subtitle: Text(crmText(failure['code'])),
        ),
        for (final issue in crmRows(failure['issues']))
          ListTile(
            title: Text(crmText(issue['message'])),
            subtitle: Text([issue['cell'], issue['header'], issue['code']]
                .whereType<String>().join(' · ')),
          ),
        for (final entry in crmMap(current['preview']).entries)
          if (const ['totals', 'expiresAt'].contains(entry.key)) ListTile(dense: true,
              title: Text(entry.key), subtitle: Text(crmText(entry.value))),
        for (final customer in crmRows(crmMap(current['preview'])['customers']))
          Card(child: ExpansionTile(
            title: Text('${customer['userName']} · ${customer['action']}'),
            subtitle: Text('原行：${crmText(customer['rows'])}'),
            children: [
              if (customer['newCustomer'] == true)
                ListTile(title: const Text('新客户类型'),
                  subtitle: Text(customer['kind'] == 'company' ? '企业客户' : '个人客户')),
              for (final summary in [crmMap(customer['summary'])])
                _ImportChanges(
                  title: [
                    '来源卡摘要',
                    if (summary['action'] != null) crmText(summary['action']),
                  ].join(' · '),
                  rows: customer['rows'],
                  changes: summary['changes'],
                ),
              for (final detail in crmRows(customer['details']))
                _ImportChanges(
                  title: '明细 ${detail['detailKey']} · ${detail['action']}',
                  rows: detail['rows'],
                  changes: detail['changes'],
                ),
              for (final issue in crmRows(customer['issues']))
                ListTile(title: Text(crmText(issue['code'])),
                    subtitle: Text(crmText(issue['message']))),
            ],
          )),
        for (final issue in crmRows(crmMap(current['preview'])['rowIssues']))
          ListTile(title: Text('第 ${issue['rowNo']} 行 · ${issue['code']}'),
              subtitle: Text(crmText(issue['message']))),
        for (final row in crmRows(current['rows']))
          ListTile(title: Text('第 ${row['rowNo']} 行 · ${crmText(row['customerName'])}'),
            subtitle: Text('${crmText(row['status'])} ${crmText(row['message'])}'),
            trailing: current['status'] == 'preview'
                ? IconButton(icon: const Icon(Icons.edit_outlined),
                    onPressed: busy ? null : () => resolve(row)) : null),
        if (current['confirmable'] == true)
          FilledButton(onPressed: busy ? null : confirm, child: const Text('确认导入')),
        if (current['result'] != null)
          ListTile(title: const Text('导入结果'), subtitle: Text(crmText(current['result']))),
      ],
    ]);
  }
}

class _ImportChanges extends StatelessWidget {
  const _ImportChanges({required this.title, required this.rows, required this.changes});
  final String title;
  final Object? rows;
  final Object? changes;

  @override
  Widget build(BuildContext context) {
    final diffs = crmRows(changes);
    return ListTile(
      title: Text(title),
      subtitle: Text([
        '原行：${crmText(rows)}',
        if (diffs.isEmpty) '字段无变化',
        for (final diff in diffs)
          '${diff['label']}：${diff['before'] ?? '空'} → ${diff['after'] ?? '空'}',
      ].join('\n')),
    );
  }
}
