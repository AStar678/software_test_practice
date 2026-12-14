import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_error.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_labels.dart';
import 'crm_profile_dialog.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

T? _firstOrNull<T>(Iterable<T> rows, bool Function(T row) test) {
  for (final row in rows) {
    if (test(row)) return row;
  }
  return null;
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
  Map<String, Object?>? _lastProjection;
  int _contactIndex = 0;
  String? _sourceKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(crmSummaryProvider);
  }

  @override
  void didUpdateWidget(covariant CrmCustomerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customerId != widget.customerId) {
      _lastProjection = null;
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
      AsyncValue<Map<String, Object?>?> projection) {
    if (projection.isRefreshing) return null;
    final value = projection.value ?? _lastProjection;
    if (value != null) _lastProjection = value;
    return value;
  }

  Future<void> load() async {
    try {
      final updated = ref.refresh(crmCustomerProvider(widget.customerId).future);
      await updated;
    } catch (_) {
      // The provider surfaces the error on the page.
    }
  }

  Set<String> editableProfileFields(
      Map<String, Object?> data, Map<String, Object?> authority) {
    final readable = (data['readableProfileFields'] as List? ?? const [])
        .map((value) => value.toString()).toSet();
    final grants = crmRows(authority['grants']);
    final allowed = <String>{};
    for (final field in const ['kind', 'name', 'phone', 'email', 'serviceNeed']) {
      if (!readable.contains(field)) continue;
      if (authority['founder'] == true || grants.any((grant) =>
          grant['category'] == 'profile' && grant['action'] == 'update' &&
          (grant['allCustomers'] == true || grant['customerId'] == widget.customerId) &&
          (grant['collection'] == true || grant['fieldKey'] == field))) {
        allowed.add(field);
      }
    }
    return allowed;
  }

  bool _granted(Map<String, Object?> authority, String category, String action) {
    if (authority['founder'] == true) return true;
    return crmRows(authority['grants']).any((grant) =>
        grant['category'] == category && grant['action'] == action &&
        (grant['allCustomers'] == true || grant['customerId'] == widget.customerId));
  }

  Future<void> edit(Map<String, Object?> data, Map<String, Object?> authority) async {
    final allowed = editableProfileFields(data, authority);
    if (allowed.isEmpty) return;
    final id = widget.customerId;
    final epoch = ref.read(accountEpochProvider);
    bool matches(Map<String, Object?>? current, Map<String, Object?>? summary) =>
        current != null && summary != null && current['rowVersion'] == data['rowVersion'] &&
        setEquals(editableProfileFields(current, summary), allowed);
    final changes = await showDialog<Map<String, Object?>>(
      context: context, builder: (_) => Consumer(builder: (context, ref, child) {
        final summary = ref.watch(crmSummaryProvider);
        final projection = ref.watch(crmCustomerProvider(id));
        final loading = summary.isLoading || projection.isLoading;
        if (ref.watch(accountEpochProvider) != epoch || (!loading &&
            !matches(projection.asData?.value, summary.asData?.value))) {
          return AlertDialog(
            content: const Text('客户资料已刷新，请重新打开编辑'),
            actions: [TextButton(onPressed: () => Navigator.pop(context),
                child: const Text('关闭'))],
          );
        }
        return Stack(alignment: Alignment.center, children: [
          Visibility(
            visible: !loading,
            maintainState: true,
            child: CrmProfileDialog(existing: data, fields: allowed),
          ),
          if (loading) const AlertDialog(content: Text('正在检查客户权限')),
        ]);
      }));
    if (changes == null || changes.isEmpty || !mounted ||
        epoch != ref.read(accountEpochProvider)) {
      return;
    }
    final summary = ref.read(crmSummaryProvider);
    final projection = ref.read(crmCustomerProvider(id));
    if (summary.isLoading || projection.isLoading ||
        !matches(projection.asData?.value, summary.asData?.value)) {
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
    final controller = TextEditingController();
    final body = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新增跟进日志'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 5,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: '跟进内容', alignLabelWithHint: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(onPressed: () {
            final text = controller.text.trim();
            if (text.isNotEmpty) Navigator.pop(context, text);
          }, child: const Text('保存')),
        ],
      ),
    );
    controller.dispose();
    if (body == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    const scope = 'crm-follow-up:create';
    final path = '/crm/customers/${widget.customerId}/follow-ups';
    final key = keys.keyFor(scope: scope, method: 'POST', path: path, body: {'body': body});
    try {
      await ref.read(crmApiProvider).write('POST', '/customers/${widget.customerId}/follow-ups',
          {'body': body}, key);
      keys.complete(scope);
      if (mounted) await load();
    } catch (caught) {
      if (mounted) showSnack(context, userMessageFor(caught));
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(crmSummaryProvider);
    final projection = ref.watch(crmCustomerProvider(widget.customerId));
    final authority = summary.value;
    if (authority == null) {
      if (summary.hasError && !summary.isLoading) {
        return PandoraPage(title: '客户详情', showBack: true,
            child: ErrorView(error: summary.error!, onRetry: () =>
                ref.invalidate(crmSummaryProvider)));
      }
      return const PandoraPage(title: '客户详情', showBack: true,
          child: LoadingView());
    }
    if (authority['entryVisible'] != true) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: EmptyView(message: '当前账号无权访问客户管理'));
    }
    if (projection.hasError && !projection.isLoading) {
      return PandoraPage(title: '客户详情', showBack: true,
          child: ErrorView(error: projection.error!, onRetry: load));
    }
    final data = _visibleProjection(projection);
    if (data == null) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: LoadingView());
    }
    final canLink = _granted(authority, 'task_link', 'create');
    final canAddFollowUp = _granted(authority, 'follow_up', 'create');
    final contacts = crmRows(data['contacts']);
    if (contacts.isNotEmpty && _contactIndex >= contacts.length) _contactIndex = 0;
    final contact = contacts.isEmpty ? null : contacts[_contactIndex];
    final sources = crmRows(data['sources']);
    final sourceKeys = [for (final source in sources) crmText(source['sourceKey'])];
    if (_sourceKey == null || !sourceKeys.contains(_sourceKey)) {
      _sourceKey = sources.isEmpty ? null : crmText(sources.first['sourceKey']);
    }
    final selectedSource = _firstOrNull(sources, (source) => source['sourceKey'] == _sourceKey);
    final tasks = crmRows(data['tasks']);
    final followUps = crmRows(data['followUps']);
    final canEdit = editableProfileFields(data, authority).isNotEmpty;
    return PandoraPage(title: crmText(data['name']), showBack: true,
      actions: [
        if (canEdit) IconButton(icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(data, authority)),
        IconButton(icon: const Icon(Icons.refresh), onPressed: load),
      ],
      child: PageStorage(bucket: storage, child: RefreshIndicator(onRefresh: load, child: ListView(
        key: const PageStorageKey('customer-detail'),
        padding: const EdgeInsets.all(16), children: [
          _SectionTitle('基础信息'),
          _InfoRow('客户名称', crmText(data['name'])),
          _InfoRow('客户类型', crmKindLabel(crmText(data['kind']))),
          for (final key in const ['phone', 'email', 'profileSource', 'remarks', 'serviceNeed'])
            if (crmText(data[key]).isNotEmpty) _InfoRow(crmLabel(key), crmText(data[key])),
          _InfoRow('创建时间', crmText(data['createdAt'])),
          if (contacts.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _contactIndex,
              decoration: const InputDecoration(labelText: '联系人'),
              items: [for (var i = 0; i < contacts.length; i++)
                DropdownMenuItem(value: i, child: Text(crmText(contacts[i]['name'])))],
              onChanged: (value) => setState(() => _contactIndex = value ?? 0),
            ),
            if (contact != null) ...[
              if (crmText(contact['title']).isNotEmpty) _InfoRow('职务', crmText(contact['title'])),
              if (crmText(contact['phone']).isNotEmpty) _InfoRow('电话', crmText(contact['phone'])),
              if (crmText(contact['email']).isNotEmpty) _InfoRow('邮箱', crmText(contact['email'])),
            ],
          ],
          const Divider(),
          _SectionTitle('额外信息'),
          if (sources.isEmpty) const Text('暂无可见来源')
          else Row(children: [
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
          const Divider(),
          Row(children: [
            const Expanded(child: _SectionTitle('任务')),
            if (data['taskReadable'] == true) TextButton(
              onPressed: () => context.push('/business/customers/${widget.customerId}/tasks'),
              child: const Text('更多')),
            if (canLink) TextButton.icon(
              onPressed: () async {
                await context.push('/tasks/new?customerId=${Uri.encodeComponent(widget.customerId)}');
                if (mounted) unawaited(load());
              }, icon: const Icon(Icons.add), label: const Text('新建任务')),
          ]),
          if (data['taskReadable'] != true) const Text('当前无客户任务查看权')
          else if (tasks.isEmpty) const Text('暂无客户任务')
          else for (final task in tasks.take(1)) ListTile(
            title: Text(crmText(task['title'])),
            subtitle: Text([crmTaskStateLabel(crmText(task['executionState'])),
              if (task['overdue'] == true) '已逾期',
              crmText(task['dueAt'])].where((value) => value.isNotEmpty).join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/business/customers/${widget.customerId}/tasks/${Uri.encodeComponent(crmText(task['taskId']))}'),
          ),
          const Divider(),
          Row(children: [
            const Expanded(child: _SectionTitle('跟进日志')),
            if (data['followUpReadable'] == true) TextButton(
              onPressed: () => context.push('/business/customers/${widget.customerId}/follow-ups'),
              child: const Text('更多')),
            if (canAddFollowUp) TextButton.icon(
              onPressed: addFollowUp, icon: const Icon(Icons.add), label: const Text('新增跟进')),
          ]),
          if (data['followUpReadable'] != true) const Text('当前无跟进日志查看权')
          else if (followUps.isEmpty) const Text('暂无跟进日志')
          else for (final followUp in followUps.take(5)) ListTile(
            title: Text(crmText(followUp['body'])),
            subtitle: Text([crmText(followUp['authorName']), crmText(followUp['createdAt'])]
                .where((value) => value.isNotEmpty).join(' · ')),
          ),
        ],
      ))),
    );
  }
}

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
