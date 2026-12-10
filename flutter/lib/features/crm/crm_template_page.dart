import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

class CrmTemplateView extends ConsumerStatefulWidget {
  const CrmTemplateView({super.key});
  @override
  ConsumerState<CrmTemplateView> createState() => _CrmTemplateViewState();
}

class _CrmTemplateViewState extends ConsumerState<CrmTemplateView> {
  List<Map<String, Object?>> sources = const [];
  Map<String, Object?>? selected;
  String? sourceKey;
  String? name;
  String kind = 'personal';
  List<Map<String, Object?>> fields = const [];
  bool busy = false;
  Object? error;
  int generation = 0;
  @override
  void initState() { super.initState(); unawaited(load()); }
  @override
  void dispose() { generation++; super.dispose(); }

  Future<void> load() async {
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    try {
      final data = await ref.read(crmApiProvider).get('/source-templates');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() => sources = crmRows(data['items']));
    } catch (caught) {
      if (mounted && ticket == generation) setState(() => error = caught);
    }
  }

  void choose(Map<String, Object?> source) {
    setState(() {
      selected = source;
      sourceKey = crmText(source['key']);
      name = crmText(source['name']);
      kind = crmText(source['defaultCustomerKind']) == 'company' ? 'company' : 'personal';
      fields = crmRows(source['fields']).where((row) => row['active'] == true).toList();
    });
  }

  void create() {
    setState(() {
      selected = null;
      sourceKey = '';
      name = '';
      kind = 'personal';
      fields = [
        {'key': 'row_no', 'header': '序号', 'type': 'identifier', 'section': 'summary',
          'importColumn': true, 'required': false, 'matchingKey': false, 'detailKey': false},
        {'key': 'user_name', 'header': '用户名称', 'type': 'text', 'section': 'summary',
          'importColumn': true, 'required': true, 'matchingKey': true, 'detailKey': false},
      ];
    });
  }

  Future<void> editField([Map<String, Object?>? existing]) async {
    final key = TextEditingController(text: crmText(existing?['key']));
    final header = TextEditingController(text: crmText(existing?['header']));
    var type = crmText(existing?['type']);
    if (type.isEmpty) type = 'text';
    var section = crmText(existing?['section']);
    if (section.isEmpty) section = 'summary';
    var required = existing?['required'] == true;
    var detailKey = existing?['detailKey'] == true;
    final result = await showDialog<Map<String, Object?>>(
      context: context, builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(existing == null ? '新增字段' : '编辑字段'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: key, decoration: const InputDecoration(labelText: '字段键')),
              TextField(controller: header, decoration: const InputDecoration(labelText: 'Excel 表头')),
              DropdownButton<String>(value: type,
                items: [for (final item in const ['text', 'identifier', 'date', 'datetime', 'integer', 'decimal'])
                  DropdownMenuItem(value: item, child: Text(item))],
                onChanged: (value) => update(() => type = value ?? type)),
              DropdownButton<String>(value: section,
                items: const [DropdownMenuItem(value: 'summary', child: Text('来源摘要')),
                  DropdownMenuItem(value: 'detail', child: Text('重复明细'))],
                onChanged: (value) => update(() => section = value ?? section)),
              SwitchListTile(title: const Text('必填列'), value: required,
                onChanged: (value) => update(() => required = value)),
              SwitchListTile(title: const Text('明细键'), value: detailKey,
                onChanged: (value) => update(() => detailKey = value)),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, {
              'key': key.text.trim(), 'header': header.text.trim(), 'type': type,
              'section': section, 'required': required, 'detailKey': detailKey,
              'matchingKey': existing?['matchingKey'] == true,
              'readOnly': existing?['readOnly'] == true,
              'importColumn': existing?['importColumn'] ?? true,
              'order': existing?['order'] ?? (fields.length + 1) * 10,
            }), child: const Text('保存')),
          ],
        ),
      ));
    key.dispose(); header.dispose();
    if (result == null || !mounted) return;
    setState(() {
      final next = [...fields];
      final index = next.indexWhere((row) => row['key'] == existing?['key']);
      if (index >= 0) { next[index] = result; } else { next.add(result); }
      fields = next;
    });
  }

  Future<void> save() async {
    if (sourceKey?.isEmpty != false || name?.isEmpty != false) return;
    final ticket = ++generation;
    final epoch = ref.read(accountEpochProvider);
    setState(() { busy = true; error = null; });
    try {
      final data = await ref.read(crmApiProvider).write('PUT',
          '/source-templates/$sourceKey', {
            'name': name, 'defaultCustomerKind': kind, 'active': true,
            'fields': fields.map((row) => {
              for (final entry in row.entries)
                if (const ['key','header','type','section','order','readOnly','matchingKey',
                  'detailKey','required','importColumn'].contains(entry.key))
                  entry.key: entry.value,
            }).toList(),
          }, 'crm-template-${DateTime.now().microsecondsSinceEpoch}');
      if (!mounted || ticket != generation || epoch != ref.read(accountEpochProvider)) return;
      setState(() { selected = data; busy = false; });
      await load();
    } catch (caught) {
      if (mounted && ticket == generation) setState(() { error = caught; busy = false; });
    }
  }

  Future<void> download() async {
    if (sourceKey == null) return;
    try {
      final bytes = await ref.read(crmApiProvider)
          .download('/source-templates/$sourceKey/workbook');
      if (!mounted) return;
      await FilePicker.saveFile(fileName: '${name ?? sourceKey}导入模板.xlsx',
          bytes: Uint8List.fromList(bytes));
    } catch (caught) {
      if (mounted) setState(() => error = caught);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    if (error != null) ErrorView(error: error!, onRetry: load),
    Wrap(spacing: 8, children: [
      for (final source in sources) ActionChip(label: Text(crmText(source['name'])),
          onPressed: () => choose(source)),
      ActionChip(label: const Text('新来源'), onPressed: create),
    ]),
    if (sourceKey != null) ...[
      TextFormField(key: ValueKey('key-$sourceKey'), initialValue: sourceKey, enabled: selected == null,
        decoration: const InputDecoration(labelText: '来源键'),
        onChanged: (value) => sourceKey = value.trim()),
      TextFormField(key: ValueKey('name-$sourceKey'), initialValue: name,
        decoration: const InputDecoration(labelText: '来源名称'),
        onChanged: (value) => name = value.trim()),
      DropdownButton<String>(value: kind,
          items: const [DropdownMenuItem(value: 'personal', child: Text('默认个人客户')),
            DropdownMenuItem(value: 'company', child: Text('默认企业客户'))],
          onChanged: (value) => setState(() => kind = value ?? kind)),
      for (final field in fields) ListTile(
        title: Text(crmText(field['header'])),
        subtitle: Text('${field['key']} · ${field['section']} · ${field['type']}'),
        onTap: () => editField(field),
        trailing: field['matchingKey'] == true ? null : IconButton(
          icon: const Icon(Icons.delete_outline), onPressed: () => setState(() =>
            fields = fields.where((row) => row['key'] != field['key']).toList())),
      ),
      OutlinedButton(onPressed: () => editField(), child: const Text('新增字段')),
      FilledButton(onPressed: busy ? null : save, child: const Text('保存模板')),
      if (selected != null) OutlinedButton(onPressed: download,
          child: const Text('下载 Excel 模板')),
      if (busy) const LinearProgressIndicator(),
    ],
  ]);
}
