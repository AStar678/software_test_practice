import 'package:flutter/material.dart';

import 'crm_labels.dart';
import 'crm_contact_validation.dart';
import 'crm_workspace_page.dart';

class CrmProfileDialog extends StatefulWidget {
  const CrmProfileDialog({
    super.key,
    this.existing,
    this.onSave,
    required this.fields,
  });
  final Map<String, Object?>? existing;
  final Set<String> fields;
  final CrmSubmit? onSave;

  @override
  State<CrmProfileDialog> createState() => _CrmProfileDialogState();
}

class _CrmProfileDialogState extends State<CrmProfileDialog>
    with CrmFormSubmission<CrmProfileDialog> {
  bool visible(String field) =>
      widget.fields.contains(field) &&
      (kind == 'personal' || !const {'phone', 'email'}.contains(field));
  late final Map<String, TextEditingController> inputs = {
    for (final field in const [
      'name',
      'phone',
      'email',
      'profileSource',
      'remarks',
    ])
      field: TextEditingController(text: crmText(widget.existing?[field])),
  };
  late String kind = crmText(widget.existing?['kind']).isEmpty
      ? 'personal'
      : crmText(widget.existing?['kind']);

  @override
  void dispose() {
    for (final input in inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? '新建客户' : '编辑客户资料'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.fields.contains('kind'))
              DropdownButtonFormField<String>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: '客户类型'),
                items: const [
                  DropdownMenuItem(value: 'personal', child: Text('个人客户')),
                  DropdownMenuItem(value: 'company', child: Text('企业客户')),
                ],
                onChanged: (value) => setState(() => kind = value ?? kind),
              ),
            for (final field in const [
              'name',
              'phone',
              'email',
              'profileSource',
              'remarks',
            ])
              if (visible(field))
                TextFormField(
                  key: ValueKey('crm-profile-$field'),
                  controller: inputs[field],
                  maxLines: field == 'remarks' ? 3 : 1,
                  decoration: InputDecoration(
                    labelText: crmProfileFieldLabels[field] ?? field,
                  ),
                  validator: field == 'name'
                      ? (value) => value == null || value.trim().isEmpty
                            ? '请输入客户名称'
                            : null
                      : (value) => validateContact(
                          field,
                          value,
                          previous: widget.existing?[field],
                        ),
                ),
            if (failure != null) Text(failure!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: saving
            ? null
            : () {
                if (!(form.currentState?.validate() ?? false)) return;
                final values = <String, Object?>{
                  if (widget.fields.contains('kind')) 'kind': kind,
                  for (final field in const [
                    'name',
                    'phone',
                    'email',
                    'profileSource',
                    'remarks',
                  ])
                    if (visible(field)) field: inputs[field]!.text.trim(),
                };
                final existing = widget.existing;
                if (existing != null) {
                  values.removeWhere(
                    (key, value) => crmText(existing[key]) == crmText(value),
                  );
                }
                submit(values, widget.onSave);
              },
        child: const Text('保存'),
      ),
    ],
  );
}
