import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/errors/app_error.dart';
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
  final storage = PageStorageBucket();
  Map<String, Object?>? _lastProjection;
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
    if (oldWidget.customerId != widget.customerId) _lastProjection = null;
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  /// 手动刷新（按钮/下拉）先撤下旧投影，避免展示过期授权资料；
  /// 后台轮询只在拿到新投影后替换，页面不会整块闪回加载态。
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
  Set<String> editableProfileFields(Map<String, Object?> data, Map<String, Object?> authority) {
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
    if (changes == null || changes.isEmpty || !mounted || epoch != ref.read(accountEpochProvider)) return;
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(userMessageFor(caught))));
      }
    }
  }
  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(crmSummaryProvider);
    final projection = ref.watch(crmCustomerProvider(widget.customerId));
    // 刷新期间保留上一份权限摘要；只有首次进入才整页加载。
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
    final grants = crmRows(authority['grants']);
    final canLink = authority['founder'] == true || grants.any((grant) =>
        grant['category'] == 'task_link' && grant['action'] == 'create' &&
        (grant['allCustomers'] == true || grant['customerId'] == widget.customerId));
    final tasks = crmRows(data['tasks']);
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
          Text(crmText(data['name']), style: Theme.of(context).textTheme.titleLarge),
          for (final key in const ['kind', 'phone', 'email', 'serviceNeed'])
            if (data.containsKey(key) && crmText(data[key]).isNotEmpty)
              ListTile(dense: true, title: Text(key), subtitle: Text(crmText(data[key]))),
          for (final (index, contact) in crmRows(data['contacts']).indexed)
            Card(child: ExpansionTile(
              // 联系人瓦片必须有独立 PageStorageKey，否则展开状态会写进
              // ListView 的滚动偏移槽位，下一次恢复滚动位置时按 double? 转换失败。
              key: PageStorageKey('contact-${contact['id'] ?? index}'),
              title: Text(crmText(contact['name']).isEmpty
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
          for (final source in crmRows(data['sources'])) _SourceCard(
              source: source, customerId: widget.customerId),
        ],
      ))),
    );
  }
}

class _SourceCard extends ConsumerWidget {
  const _SourceCard({required this.source, required this.customerId});
  final Map<String, Object?> source;
  final String customerId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = crmMap(source['summary']);
    final sourceKey = source['sourceKey'];
    final store = sourceKey == 'store';
    final collapsed = store ? {
      if (summary.containsKey('member_expiry')) 'member_expiry': summary['member_expiry'],
      if (source.containsKey('latestOrderStatus')) '最近订单状态': source['latestOrderStatus'],
    } : summary;
    final epoch = ref.watch(accountEpochProvider);
    return Card(child: ExpansionTile(
      key: PageStorageKey(sourceKey),
      title: Text(crmText(source['name'])),
      subtitle: collapsed.isEmpty ? null : Text(collapsed.entries
          .map((entry) => '${entry.key}: ${entry.value}').join(' · '),
          maxLines: 2, overflow: TextOverflow.ellipsis),
      children: [
        for (final entry in summary.entries)
          ListTile(dense: true, title: Text(entry.key), subtitle: Text(crmText(entry.value))),
        for (final detail in crmRows(source['details']))
          ListTile(title: Text(crmText(detail['detailKey']).isEmpty
              ? '来源明细' : crmText(detail['detailKey'])),
            subtitle: Text(_detailSummary(crmMap(detail['fields']), store)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDialog<void>(context: context,
                builder: (_) => Consumer(builder: (context, ref, child) {
                  final projection = ref.watch(crmCustomerProvider(customerId));
                  Map<String, Object?>? visibleSource;
                  Map<String, Object?>? visibleDetail;
                  if (epoch == ref.watch(accountEpochProvider) && !projection.isLoading) {
                    for (final card in crmRows(projection.asData?.value?['sources'])) {
                      if (card['sourceKey'] != sourceKey) continue;
                      visibleSource = card;
                      for (final row in crmRows(card['details'])) {
                        if (row['id'] == detail['id']) { visibleDetail = row; break; }
                      }
                    }
                  }
                  return AlertDialog(
                  title: Text(visibleDetail == null ? '来源明细' : crmText(visibleSource?['name'])),
                  content: SingleChildScrollView(child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (visibleDetail == null) Text(projection.isLoading
                          ? '正在检查客户权限' : '当前无可见明细'),
                      for (final entry in crmMap(visibleDetail?['fields']).entries)
                      ListTile(title: Text(entry.key), subtitle: Text(crmText(entry.value)))],
                  )),
                  actions: [TextButton(onPressed: () => Navigator.pop(context),
                      child: const Text('关闭'))],
                ); }))),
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

  String _detailSummary(Map<String, Object?> fields, bool store) {
    if (!store) {
      return fields.entries.take(3)
          .map((entry) => '${entry.key}: ${entry.value}').join(' · ');
    }
    const labels = {
      'goods_info': '商品信息', 'order_status': '订单状态',
      'pay_status': '支付状态', 'ordered_at': '下单时间',
    };
    return [
      for (final entry in labels.entries)
        if (fields[entry.key] != null) '${entry.value}：${fields[entry.key]}',
    ].join(' · ');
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
