import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_error.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_follow_up_page.dart';
import 'crm_labels.dart';
import 'crm_profile_dialog.dart';
import 'crm_providers.dart';
import 'crm_visibility.dart';
import 'crm_workspace_page.dart';

T? _firstOrNull<T>(Iterable<T> rows, bool Function(T row) test) {
  for (final row in rows) {
    if (test(row)) return row;
  }
  return null;
}

String _formatted(Object? value, String Function(DateTime instant) format) {
  final text = crmText(value);
  final instant = DateTime.tryParse(text);
  return instant == null ? text : format(instant);
}

class CrmCustomerPage extends ConsumerStatefulWidget {
  const CrmCustomerPage({super.key, required this.customerId});
  final String customerId;
  @override
  ConsumerState<CrmCustomerPage> createState() => _CrmCustomerPageState();
}

class _CrmCustomerPageState extends ConsumerState<CrmCustomerPage>
    with WidgetsBindingObserver {
  final storage = PageStorageBucket();
  int _contactIndex = 0;
  String? _sourceKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(crmSummaryProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(crmSummaryProvider);
  }

  @override
  void didUpdateWidget(covariant CrmCustomerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customerId != widget.customerId) {
      _contactIndex = 0;
      _sourceKey = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Map<String, Object?>? _visibleProjection(
      AsyncValue<Map<String, Object?>?> projection, int epoch) {
    final value = projection.value;
    return value != null && value['_accountEpoch'] == epoch ? value : null;
  }

  Future<void> load() async {
    try {
      final updated = ref.refresh(crmCustomerProvider(widget.customerId).future);
      await updated;
    } catch (_) {
      // The provider surfaces the error on the page.
    }
  }

  /// Only the founder may maintain customer profiles; ordinary employees can be granted reads and
  /// follow-up creation only.
  Set<String> editableProfileFields(
      Map<String, Object?> data, Map<String, Object?> authority) {
    if (authority['founder'] != true) return const {};
    final readable = (data['readableProfileFields'] as List? ?? const [])
        .map((value) => value.toString()).toSet();
    return {
      for (final field in const ['kind', 'name', 'phone', 'email', 'profileSource', 'remarks'])
        if (readable.contains(field)) field,
    };
  }

  Future<void> edit(Map<String, Object?> data, Map<String, Object?> authority) async {
    final allowed = editableProfileFields(data, authority);
    if (allowed.isEmpty) return;
    final id = widget.customerId;
    final epoch = ref.read(accountEpochProvider);
    bool matches(Map<String, Object?>? current, Map<String, Object?>? summary) =>
        current != null && summary != null && current['rowVersion'] == data['rowVersion'] &&
        _sameFields(editableProfileFields(current, summary), allowed);
    final changes = await showDialog<Map<String, Object?>>(
      context: context, builder: (_) => Consumer(builder: (context, ref, child) {
        final summary = ref.watch(crmSummaryViewProvider).value;
        final projection = ref.watch(crmCustomerProvider(id)).value;
        if (ref.watch(accountEpochProvider) != epoch) {
          return AlertDialog(
            content: const Text('账号已切换，请重新进入客户管理'),
            actions: [TextButton(onPressed: () => Navigator.pop(context),
                child: const Text('关闭'))],
          );
        }
        if (summary == null || projection == null) {
          return const AlertDialog(content: Text('正在检查客户权限'));
        }
        if (!matches(projection, summary)) {
          return AlertDialog(
            content: const Text('客户资料已刷新，请重新打开编辑'),
            actions: [TextButton(onPressed: () => Navigator.pop(context),
                child: const Text('关闭'))],
          );
        }
        return CrmProfileDialog(existing: data, fields: allowed);
      }));
    if (changes == null || changes.isEmpty || !mounted ||
        epoch != ref.read(accountEpochProvider)) {
      return;
    }
    final summary = ref.read(crmSummaryViewProvider).value;
    final projection = ref.read(crmCustomerProvider(id)).value;
    if (summary == null || projection == null || !matches(projection, summary)) {
      return;
    }
    final keys = ref.read(operationKeysProvider);
    final scope = 'crm-customer:${widget.customerId}';
    final path = '/crm/customers/${widget.customerId}';
    final key = keys.keyFor(scope: scope, method: 'PATCH', path: path, body: changes);
    try {
      await ref.read(crmApiProvider).write('PATCH', '/customers/${widget.customerId}',
          changes, key, version: (data['rowVersion'] as num).toInt());
      keys.complete(scope);
      if (mounted) await load();
    } catch (caught) {
      if (mounted && epoch == ref.read(accountEpochProvider)) {
        showSnack(context, userMessageFor(caught));
      }
    }
  }

  Future<void> addFollowUp() async {
    final id = widget.customerId;
    if (await addCrmFollowUp(context, ref, id) && mounted &&
        id == widget.customerId && ref.read(crmAccessProvider(
          (customerId: id, category: 'follow_up', action: 'read')))) {
      await load();
    }
  }

  Map<String, Object?> _visibleContact(
      Map<String, Object?> contact, Set<String> readable) {
    final result = <String, Object?>{
      'id': contact['id'],
      'rowVersion': contact['rowVersion'],
    };
    for (final key in readable) {
      if (contact.containsKey(key)) result[key] = contact[key];
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(crmSummaryViewProvider);
    final projection = ref.watch(crmCustomerProvider(widget.customerId));
    final epoch = ref.watch(accountEpochProvider);
    final authority = summary.value;
    final now = ref.watch(crmGrantClockProvider).value;
    final zone = ref.watch(companyTimeZoneProvider);
    String format(Object? value) =>
        _formatted(value, zone.formatDateTime);
    if (authority == null) {
      if (summary.hasError && !summary.isLoading) {
        return PandoraPage(title: '客户详情', showBack: true,
            child: ErrorView(error: summary.error!, onRetry: () =>
                ref.invalidate(crmSummaryProvider)));
      }
      return const PandoraPage(title: '客户详情', showBack: true,
          child: LoadingView());
    }
    if (authority['entryVisible'] != true ||
        !crmCustomerNameReadable(authority, widget.customerId, now)) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: EmptyView(message: '当前账号无权访问客户管理'));
    }
    if (projection.hasError) {
      return PandoraPage(title: '客户详情', showBack: true,
          child: ErrorView(error: projection.error!, onRetry: load));
    }
    final data = _visibleProjection(projection, epoch);
    if (data == null) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: LoadingView());
    }
    final readProfile = crmReadableProfileFields(authority, widget.customerId, now);
    final readContacts = crmReadableContactFields(authority, widget.customerId, now);
    final contacts = [
      for (final contact in crmRows(data['contacts']))
        _visibleContact(contact, readContacts),
    ].where((contact) => contact.keys.any((key) =>
        key != 'id' && key != 'rowVersion')).toList();
    if (contacts.isNotEmpty && _contactIndex >= contacts.length) _contactIndex = 0;
    final contact = contacts.isEmpty ? null : contacts[_contactIndex];
    final sources = <Map<String, Object?>>[];
    for (final source in crmRows(data['sources'])) {
      final visible = crmVisibleSource(
        source,
        crmReadableSourceFields(
          authority, widget.customerId, crmText(source['sourceKey']), now),
      );
      if (visible != null) sources.add(visible);
    }
    final sourceKeys = [for (final source in sources) crmText(source['sourceKey'])];
    if (_sourceKey == null || !sourceKeys.contains(_sourceKey)) {
      _sourceKey = sources.isEmpty ? null : crmText(sources.first['sourceKey']);
    }
    final selectedSource = _firstOrNull(sources, (source) => source['sourceKey'] == _sourceKey);
    final taskReadable = ref.watch(crmAccessProvider(
      (customerId: widget.customerId, category: 'customer_task', action: 'read')));
    final canCreateTask = authority['founder'] == true;
    final canReadFollowUp = ref.watch(crmAccessProvider(
      (customerId: widget.customerId, category: 'follow_up', action: 'read')));
    final canAddFollowUp = ref.watch(crmAccessProvider(
      (customerId: widget.customerId, category: 'follow_up', action: 'create')));
    final tasks = crmRows(data['tasks']);
    final followUps = crmRows(data['followUps']);
    final canEdit = editableProfileFields(data, authority).isNotEmpty;
    final kind = readProfile.contains('kind') ? crmText(data['kind']) : '';
    final personal = kind == 'personal';
    return PandoraPage(title: crmText(data['name']), showBack: true,
      actions: [
        if (canEdit) IconButton(tooltip: '编辑客户资料', icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(data, authority)),
        IconButton(tooltip: '刷新客户详情', icon: const Icon(Icons.refresh), onPressed: load),
      ],
      child: PageStorage(bucket: storage, child: RefreshIndicator(onRefresh: load, child: ListView(
        key: const PageStorageKey('customer-detail'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16), children: [
          const _SectionTitle('基础信息'),
          if (readProfile.contains('name') && data.containsKey('name'))
            _InfoRow(personal ? '姓名' : '名称', crmText(data['name'])),
          if (personal || kind.isEmpty) ...[
            if (readProfile.contains('phone') && data.containsKey('phone'))
              _InfoRow('电话', crmText(data['phone'])),
            if (readProfile.contains('email') && data.containsKey('email'))
              _InfoRow('邮箱', crmText(data['email'])),
          ],
          if (readProfile.contains('profileSource') && data.containsKey('profileSource'))
            _InfoRow('来源', crmText(data['profileSource'])),
          if (readProfile.contains('remarks') && data.containsKey('remarks'))
            _InfoRow('备注', crmText(data['remarks'])),
          if (readProfile.contains('createdAt') && data.containsKey('createdAt'))
            _InfoRow('创建时间', format(data['createdAt'])),
          if (contacts.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _contactIndex,
              decoration: const InputDecoration(labelText: '联系人'),
              items: [for (var i = 0; i < contacts.length; i++)
                DropdownMenuItem(value: i, child: Text(_contactLabel(contacts[i], i)))],
              onChanged: (value) => setState(() => _contactIndex = value ?? 0),
            ),
            if (contact != null) ...[
              if (readContacts.contains('phone') && contact.containsKey('phone'))
                _InfoRow('电话', crmText(contact['phone'])),
              if (readContacts.contains('email') && contact.containsKey('email'))
                _InfoRow('邮箱', crmText(contact['email'])),
            ],
          ],
          if (sources.isNotEmpty) ...[
            const Divider(),
            const _SectionTitle('额外信息'),
            Row(children: [
              Expanded(child: DropdownButtonFormField<String>(
                initialValue: _sourceKey,
                decoration: const InputDecoration(labelText: '信息来源'),
                items: [for (final source in sources) DropdownMenuItem(
                  value: crmText(source['sourceKey']), child: Text(crmText(source['name'])))],
                onChanged: (value) => setState(() => _sourceKey = value),
              )),
              const SizedBox(width: 8),
              TextButton(
                onPressed: selectedSource == null ? null : () => context.push(
                    '/business/customers/${widget.customerId}/sources/${Uri.encodeComponent(crmText(selectedSource['sourceKey']))}'),
                child: const Text('查看'),
              ),
            ]),
          ],
          if (taskReadable || canCreateTask) ...[
            const Divider(),
            Row(children: [
              const Expanded(child: _SectionTitle('任务')),
              if (taskReadable) TextButton(
                onPressed: () => context.push('/business/customers/${widget.customerId}/tasks'),
                child: const Text('更多')),
              if (canCreateTask) TextButton.icon(
                onPressed: () async {
                  await context.push('/tasks/new?customerId=${Uri.encodeComponent(widget.customerId)}');
                  if (mounted) unawaited(load());
                }, icon: const Icon(Icons.add), label: const Text('新建任务')),
            ]),
            if (taskReadable && tasks.isEmpty) const Text('暂无关联任务')
            else if (taskReadable) for (final task in tasks.take(1)) ListTile(
              title: Text(crmText(task['title'])),
              subtitle: Text([crmTaskStateLabel(crmText(task['executionState'])),
                if (task['overdue'] == true) '已逾期',
                if (crmText(task['dueAt']).isNotEmpty) format(task['dueAt']),
                if (crmText(task['dueDate']).isNotEmpty) crmText(task['dueDate'])]
                  .where((value) => value.isNotEmpty).join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/business/customers/${widget.customerId}/tasks/${Uri.encodeComponent(crmText(task['taskId']))}'),
            ),
          ],
          if (canReadFollowUp || canAddFollowUp) ...[
            const Divider(),
            Row(children: [
              const Expanded(child: _SectionTitle('跟进日志')),
              if (canReadFollowUp) TextButton(
                onPressed: () => context.push('/business/customers/${widget.customerId}/follow-ups'),
                child: const Text('更多')),
              if (canAddFollowUp) TextButton.icon(
                onPressed: addFollowUp, icon: const Icon(Icons.add), label: const Text('新增跟进')),
            ]),
            if (canReadFollowUp && followUps.isEmpty) const Text('暂无跟进日志')
            else if (canReadFollowUp) for (final followUp in followUps.take(5)) ListTile(
              title: Text(crmText(followUp['body'])),
              subtitle: Text([crmText(followUp['authorName']), format(followUp['createdAt'])]
                  .where((value) => value.isNotEmpty).join(' · ')),
            ),
          ],
        ],
      ))),
    );
  }

  String _contactLabel(Map<String, Object?> contact, int index) {
    final name = crmText(contact['name']);
    if (name.isNotEmpty) return name;
    final phone = crmText(contact['phone']);
    if (phone.isNotEmpty) return phone;
    final email = crmText(contact['email']);
    if (email.isNotEmpty) return email;
    return '联系人 ${index + 1}';
  }
}

bool _sameFields(Set<String> left, Set<String> right) =>
    left.length == right.length && left.containsAll(right);

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value.isEmpty ? '未设置' : value),
  );
}
