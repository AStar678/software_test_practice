import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_profile_dialog.dart';
import 'crm_workspace_page.dart';

class CrmCustomerPage extends ConsumerStatefulWidget {
  const CrmCustomerPage({super.key, required this.customerId});
  final String customerId;
  @override
  ConsumerState<CrmCustomerPage> createState() => _CrmCustomerPageState();
}

class _CrmCustomerPageState extends ConsumerState<CrmCustomerPage>
    with WidgetsBindingObserver {
  Map<String, Object?>? customer;
  Object? error;
  int request = 0;
  Timer? refreshTimer;
  Timer? expiryTimer;
  String? scheduledExpiry;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) => load());
    unawaited(load());
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(load());
  }
  @override
  void dispose() {
    request++;
    refreshTimer?.cancel();
    expiryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  Future<void> load() async {
    final ticket = ++request;
    final epoch = ref.read(accountEpochProvider);
    if (!mounted) return;
    setState(() { customer = null; error = null; });
    try {
      final data = await ref.read(crmApiProvider).get('/customers/${widget.customerId}');
      if (!mounted || ticket != request || epoch != ref.read(accountEpochProvider)) return;
      setState(() => customer = data);
    } catch (caught) {
      if (!mounted || ticket != request || epoch != ref.read(accountEpochProvider)) return;
      setState(() { customer = null; error = caught; });
    }
  }
  Future<void> edit(Map<String, Object?> data, Map<String, Object?> authority) async {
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
    if (allowed.isEmpty) return;
    final changes = await showDialog<Map<String, Object?>>(
      context: context, builder: (_) => CrmProfileDialog(existing: data, fields: allowed));
    if (changes == null || changes.isEmpty || !mounted) return;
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
      if (mounted) setState(() => error = caught);
    }
  }
  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(crmSummaryProvider);
    final authority = summary.asData?.value;
    final expiry = authority?['nextGrantExpiry']?.toString();
    if (!summary.isLoading && expiry != scheduledExpiry) {
      expiryTimer?.cancel();
      scheduledExpiry = expiry;
      final delay = authority == null ? null : crmExpiryDelay(authority);
      if (delay != null) {
        expiryTimer = Timer(delay, () {
          if (mounted) ref.invalidate(crmSummaryProvider);
        });
      }
    }
    if (summary.isLoading) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: LoadingView());
    }
    if (summary.asData?.value['entryVisible'] != true) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: EmptyView(message: '当前账号无权访问客户管理'));
    }
    if (error != null) {
      return PandoraPage(title: '客户详情', showBack: true,
          child: ErrorView(error: error!, onRetry: load));
    }
    final data = customer;
    if (data == null) {
      return const PandoraPage(title: '客户详情', showBack: true,
          child: LoadingView());
    }
    final grants = crmRows(summary.asData?.value['grants']);
    final canLink = summary.asData?.value['founder'] == true || grants.any((grant) =>
        grant['category'] == 'task_link' && grant['action'] == 'create' &&
        (grant['allCustomers'] == true || grant['customerId'] == widget.customerId));
    final tasks = crmRows(data['tasks']);
    final readableProfile = (data['readableProfileFields'] as List? ?? const [])
        .map((value) => value.toString()).toSet();
    final canEdit = readableProfile.any((field) =>
        summary.asData?.value['founder'] == true || grants.any((grant) =>
          grant['category'] == 'profile' && grant['action'] == 'update' &&
          (grant['allCustomers'] == true || grant['customerId'] == widget.customerId) &&
          (grant['collection'] == true || grant['fieldKey'] == field)));
    return PandoraPage(title: crmText(data['name']), showBack: true,
      actions: [
        if (canEdit) IconButton(icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(data, summary.asData!.value)),
        IconButton(icon: const Icon(Icons.refresh), onPressed: load),
      ],
      child: RefreshIndicator(onRefresh: load, child: ListView(
        padding: const EdgeInsets.all(16), children: [
          Text(crmText(data['name']), style: Theme.of(context).textTheme.titleLarge),
          for (final key in const ['kind', 'phone', 'email', 'serviceNeed'])
            if (data.containsKey(key) && crmText(data[key]).isNotEmpty)
              ListTile(dense: true, title: Text(key), subtitle: Text(crmText(data[key]))),
          for (final contact in crmRows(data['contacts']))
            Card(child: ExpansionTile(title: Text(crmText(contact['name']).isEmpty
                ? '联系人' : crmText(contact['name'])), children: [
              for (final entry in contact.entries)
                if (!const {'id', 'rowVersion', 'name'}.contains(entry.key) && entry.value != null)
                  ListTile(dense: true, title: Text(entry.key),
                      subtitle: Text(crmText(entry.value))),
            ])),
          const Divider(),
          Row(children: [
            const Expanded(child: Text('待跟进任务')),
            if (canLink) TextButton.icon(
              onPressed: () async {
                await context.push('/tasks/new?customerId=${Uri.encodeComponent(widget.customerId)}');
                if (mounted) unawaited(load());
              }, icon: const Icon(Icons.add), label: const Text('新建任务')),
          ]),
          if (tasks.isEmpty) const ListTile(title: Text('暂无可见待跟进任务')),
          for (final task in tasks)
            ListTile(title: Text(crmText(task['title'])),
              subtitle: Text([crmText(task['dueAt']),
                if (task['overdue'] == true) '已逾期'].where((s) => s.isNotEmpty).join(' · ')),
              onTap: () async {
                await context.push('/tasks/${task['taskId']}');
                if (mounted) unawaited(load());
              }),
          const Divider(),
          Text('信息来源', style: Theme.of(context).textTheme.titleMedium),
          for (final source in crmRows(data['sources'])) _SourceCard(source: source),
        ],
      )),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.source});
  final Map<String, Object?> source;
  @override
  Widget build(BuildContext context) {
    final summary = crmMap(source['summary']);
    return Card(child: ExpansionTile(
      title: Text(crmText(source['name'])),
      subtitle: summary.isEmpty ? null : Text(summary.entries
          .map((entry) => '${entry.key}: ${entry.value}').join(' · '),
          maxLines: 2, overflow: TextOverflow.ellipsis),
      children: [
        for (final entry in summary.entries)
          ListTile(dense: true, title: Text(entry.key), subtitle: Text(crmText(entry.value))),
        for (final detail in crmRows(source['details']))
          ListTile(title: Text(crmText(detail['detailKey']).isEmpty
              ? '来源明细' : crmText(detail['detailKey'])),
            subtitle: Text(crmMap(detail['fields']).entries.take(3)
                .map((entry) => '${entry.key}: ${entry.value}').join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDialog<void>(context: context,
                builder: (context) => AlertDialog(
                  title: Text(crmText(source['name'])),
                  content: SingleChildScrollView(child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [for (final entry in crmMap(detail['fields']).entries)
                      ListTile(title: Text(entry.key), subtitle: Text(crmText(entry.value)))],
                  )),
                  actions: [TextButton(onPressed: () => Navigator.pop(context),
                      child: const Text('关闭'))],
                ))),
        for (final membership in crmRows(source['memberships']))
          _MembershipCard(membership: membership),
        for (final record in crmRows(source['legacyHistory']))
          ExpansionTile(title: Text(crmText(record['title'])),
            subtitle: Text('历史业务 · ${crmText(record['businessDate'])}'),
            children: [
              ListTile(dense: true, title: const Text('状态'),
                  subtitle: Text(crmText(record['status']))),
              for (final contribution in crmRows(record['contributions']))
                ListTile(dense: true,
                  title: Text(crmText(contribution['employeeName'])),
                  subtitle: Text('贡献角色 · ${crmText(contribution['role'])}')),
            ]),
      ],
    ));
  }
}

class _MembershipCard extends StatelessWidget {
  const _MembershipCard({required this.membership});
  final Map<String, Object?> membership;

  @override
  Widget build(BuildContext context) {
    final fields = crmMap(membership['fields']);
    final title = crmText(fields['membership_type']);
    return ExpansionTile(title: Text(title.isEmpty ? '会员记录' : title),
      subtitle: Text([crmText(fields['start_date']), crmText(fields['end_date'])]
          .where((value) => value.isNotEmpty).join(' — ')),
      children: [
        for (final entry in fields.entries)
          ListTile(dense: true, title: Text(entry.key),
              subtitle: Text(crmText(entry.value))),
        for (final benefit in crmRows(membership['benefits']))
          ExpansionTile(title: Text(crmText(crmMap(benefit['fields'])['benefit_name']).isEmpty
              ? '会员权益' : crmText(crmMap(benefit['fields'])['benefit_name'])),
            children: [
              for (final entry in crmMap(benefit['fields']).entries)
                ListTile(dense: true, title: Text(entry.key),
                    subtitle: Text(crmText(entry.value))),
              for (final fulfillment in crmRows(benefit['fulfillments']))
                ExpansionTile(title: const Text('履约记录'), children: [
                  for (final entry in crmMap(fulfillment['fields']).entries)
                    ListTile(dense: true, title: Text(entry.key),
                        subtitle: Text(crmText(entry.value))),
                ]),
            ]),
      ]);
  }
}
