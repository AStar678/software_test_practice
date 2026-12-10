import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_import_page.dart';
import 'crm_template_page.dart';
import 'crm_grants_page.dart';
import 'crm_profile_dialog.dart';

List<Map<String, Object?>> crmRows(Object? value) => value is List
    ? [for (final row in value) if (row is Map) Map<String, Object?>.from(row)]
    : const [];
String crmText(Object? value) => value?.toString() ?? '';
Map<String, Object?> crmMap(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : const {};

class CrmWorkspacePage extends ConsumerStatefulWidget {
  const CrmWorkspacePage({super.key, this.section});
  final String? section;

  @override
  ConsumerState<CrmWorkspacePage> createState() => _CrmWorkspacePageState();
}

class _CrmWorkspacePageState extends ConsumerState<CrmWorkspacePage>
    with WidgetsBindingObserver {
  Timer? authorityTimer;
  Timer? expiryTimer;
  String? scheduledExpiry;
  String customerQuery = '';
  String customerFilter = 'all';
  final customerStorage = PageStorageBucket();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    authorityTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) ref.invalidate(crmSummaryProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(crmSummaryProvider);
  }

  @override
  void dispose() {
    authorityTimer?.cancel();
    expiryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authority = ref.watch(crmSummaryProvider);
    final summary = authority.asData?.value;
    final expiry = summary?['nextGrantExpiry']?.toString();
    if (!authority.isLoading && expiry != scheduledExpiry) {
      expiryTimer?.cancel();
      scheduledExpiry = expiry;
      final delay = summary == null ? null : crmExpiryDelay(summary);
      if (delay != null) {
        expiryTimer = Timer(delay, () {
          if (mounted) ref.invalidate(crmSummaryProvider);
        });
      }
    }
    return authority.when(
      skipLoadingOnRefresh: false,
      loading: () => const PandoraPage(title: '客户管理', showBack: true,
          child: LoadingView(label: '正在检查客户权限')),
      error: (error, _) => PandoraPage(title: '客户管理', showBack: true,
          child: ErrorView(error: error,
              onRetry: () => ref.invalidate(crmSummaryProvider))),
      data: (summary) {
        final founder = summary['founder'] == true;
        final scope = crmMap(summary['customerScope']);
        final canBrowse = founder || scope['all'] == true ||
            (scope['customerIds'] is List && (scope['customerIds'] as List).isNotEmpty);
        final canReport = summary['report'] == true;
        final section = widget.section ?? (canBrowse ? 'customers' : 'report');
        final allowed = summary['entryVisible'] == true && switch (section) {
          'customers' => canBrowse,
          'report' => canReport,
          'import' || 'templates' || 'grants' => founder,
          _ => false,
        };
        if (!allowed) {
          return const PandoraPage(title: '客户管理', showBack: true,
              child: EmptyView(message: '当前账号无权访问此页面'));
        }
        return PandoraPage(
          title: switch (section) {
            'report' => '客户报表',
            'import' => 'Excel 导入',
            'templates' => '来源模板',
            'grants' => '客户授权',
            _ => '客户管理',
          },
          showBack: true,
          actions: [IconButton(
            tooltip: '刷新权限', icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(crmSummaryProvider),
          )],
          child: switch (section) {
            'report' => const CrmReportView(),
            'import' => const CrmImportView(),
            'templates' => const CrmTemplateView(),
            'grants' => const CrmGrantsView(),
            _ => PageStorage(bucket: customerStorage, child: CrmCustomerList(
              summary: summary,
              initialQuery: customerQuery,
              initialFilter: customerFilter,
              onStateChanged: (query, filter) {
                customerQuery = query;
                customerFilter = filter;
              },
            )),
          },
        );
      },
    );
  }
}

class CrmCustomerList extends ConsumerStatefulWidget {
  const CrmCustomerList({super.key, required this.summary,
      required this.initialQuery, required this.initialFilter,
      required this.onStateChanged});
  final Map<String, Object?> summary;
  final String initialQuery;
  final String initialFilter;
  final void Function(String query, String filter) onStateChanged;

  @override
  ConsumerState<CrmCustomerList> createState() => _CrmCustomerListState();
}

class _CrmCustomerListState extends ConsumerState<CrmCustomerList> {
  late final TextEditingController search;
  List<Map<String, Object?>> rows = const [];
  late String filter;
  Object? error;
  bool loading = true;
  int request = 0;

  @override
  void initState() {
    super.initState();
    search = TextEditingController(text: widget.initialQuery);
    filter = widget.initialFilter;
    unawaited(load());
  }

  @override
  void dispose() {
    request++;
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    widget.onStateChanged(search.text, filter);
    final ticket = ++request;
    final epoch = ref.read(accountEpochProvider);
    setState(() { loading = true; error = null; rows = const []; });
    try {
      final api = ref.read(crmApiProvider);
      final list = await api.get('/customers', {
        'q': search.text.trim(), 'limit': 200,
      });
      var result = crmRows(list['items']);
      if (filter != 'all') {
        final mine = ref.read(currentUserProvider)?.id;
        final selected = <Map<String, Object?>>[];
        for (final customer in result) {
          try {
            final tasks = await api.get('/customers/${customer['id']}/tasks',
                {'status': filter == 'overdue' ? 'overdue' : 'open', 'limit': 200});
            final visible = crmRows(tasks['items']);
            if (filter == 'overdue' || visible.any((task) =>
                (task['assigneeIds'] as List? ?? const []).contains(mine))) {
              if (visible.isNotEmpty) selected.add(customer);
            }
          } catch (_) {
            // A customer may be readable without the separate task-link grant.
          }
        }
        result = selected;
      }
      if (!mounted || ticket != request || epoch != ref.read(accountEpochProvider)) return;
      setState(() { rows = result; loading = false; });
    } catch (caught) {
      if (!mounted || ticket != request || epoch != ref.read(accountEpochProvider)) return;
      setState(() { error = caught; loading = false; rows = const []; });
    }
  }

  Future<void> create() async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => const CrmProfileDialog(
        fields: {'kind', 'name', 'phone', 'email', 'serviceNeed'}),
    );
    if (values == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    const scope = 'crm-customer:create';
    final key = keys.keyFor(scope: scope, method: 'POST',
        path: '/crm/customers', body: values);
    try {
      final result = await ref.read(crmApiProvider)
          .write('POST', '/customers', values, key);
      keys.complete(scope);
      if (!mounted) return;
      await load();
      if (mounted) await context.push('/business/customers/${result['id']}');
    } catch (caught) {
      if (mounted) setState(() => error = caught);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grants = crmRows(widget.summary['grants']);
    final canCreate = widget.summary['founder'] == true || grants.any((grant) =>
        grant['category'] == 'profile' && grant['action'] == 'create' &&
        grant['allCustomers'] == true && grant['collection'] == true);
    return Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      TextField(controller: search, onSubmitted: (_) => load(),
          decoration: InputDecoration(labelText: '搜索可见客户',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: load))),
      Wrap(spacing: 8, children: [
        if (canCreate) TextButton(onPressed: create, child: const Text('新建客户')),
        for (final item in const [('all', '全部'), ('mine', '我的待跟进'), ('overdue', '已逾期')])
          ChoiceChip(label: Text(item.$2), selected: filter == item.$1,
              onSelected: (_) { setState(() => filter = item.$1); unawaited(load()); }),
      ]),
      Wrap(spacing: 8, children: [
        if (widget.summary['report'] == true)
          TextButton(onPressed: () => context.push('/business/report'), child: const Text('报表')),
        if (widget.summary['founder'] == true) ...[
          TextButton(onPressed: () => context.push('/business/import'), child: const Text('导入')),
          TextButton(onPressed: () => context.push('/business/templates'), child: const Text('模板')),
          TextButton(onPressed: () => context.push('/business/grants'), child: const Text('授权')),
        ],
      ]),
    ])),
    Expanded(child: loading ? const LoadingView(label: '正在读取客户')
        : error != null ? ErrorView(error: error!, onRetry: load)
        : RefreshIndicator(onRefresh: load, child: ListView.builder(
            key: const PageStorageKey('crm-customer-list'),
            itemCount: rows.isEmpty ? 1 : rows.length,
            itemBuilder: (context, index) {
              if (rows.isEmpty) return const ListTile(title: Text('暂无可见客户'));
              final row = rows[index];
              return ListTile(title: Text(crmText(row['name'])),
                subtitle: Text([crmText(row['phone']), crmText(row['email'])]
                    .where((value) => value.isNotEmpty).join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async { await context.push('/business/customers/${row['id']}');
                    if (mounted) unawaited(load()); },
              );
            },
          ))),
  ]);
  }
}

class CrmReportView extends ConsumerStatefulWidget {
  const CrmReportView({super.key});
  @override
  ConsumerState<CrmReportView> createState() => _CrmReportViewState();
}

class _CrmReportViewState extends ConsumerState<CrmReportView> {
  Map<String, Object?>? report;
  List<Map<String, Object?>> assignees = const [];
  String? employeeId;
  Object? error;
  int request = 0;
  bool overdue = false;
  @override
  void initState() { super.initState(); unawaited(load()); unawaited(loadAssignees()); }
  @override
  void dispose() { request++; super.dispose(); }
  Future<void> loadAssignees() async {
    try {
      final data = await ref.read(crmApiProvider).get('/reports/assignees');
      if (mounted) setState(() => assignees = crmRows(data['items']));
    } catch (_) {
      if (mounted) setState(() => assignees = const []);
    }
  }
  Future<void> load() async {
    final ticket = ++request;
    final epoch = ref.read(accountEpochProvider);
    setState(() { report = null; error = null; });
    try {
      final data = await ref.read(crmApiProvider).get('/reports/follow-ups',
          {'overdue': overdue, 'employeeId': employeeId, 'limit': 200});
      if (!mounted || ticket != request || epoch != ref.read(accountEpochProvider)) return;
      setState(() => report = data);
    } catch (caught) {
      if (!mounted || ticket != request || epoch != ref.read(accountEpochProvider)) return;
      setState(() => error = caught);
    }
  }
  @override
  Widget build(BuildContext context) {
    if (error != null) return ErrorView(error: error!, onRetry: load);
    if (report == null) return const LoadingView();
    final totals = crmMap(report!['totals']);
    return RefreshIndicator(onRefresh: load, child: ListView(children: [
      DropdownButtonFormField<String>(initialValue: employeeId ?? '',
        decoration: const InputDecoration(labelText: '任务负责人'),
        items: [const DropdownMenuItem(value: '', child: Text('全部负责人')),
          for (final row in assignees) DropdownMenuItem(
            value: crmText(row['id']), child: Text(crmText(row['name'])))],
        onChanged: (value) { setState(() => employeeId = value?.isEmpty == true ? null : value);
          unawaited(load()); }),
      SwitchListTile(title: const Text('只看逾期'), value: overdue,
          onChanged: (value) { setState(() => overdue = value); unawaited(load()); }),
      ListTile(title: Text('待跟进客户 ${totals['customers'] ?? 0} · 任务 ${totals['tasks'] ?? 0}'),
          subtitle: Text('逾期任务 ${totals['overdueTasks'] ?? 0}')),
      for (final row in crmRows(report!['tasks']))
        ListTile(title: Text(crmText(row['title'])),
          subtitle: Text(crmText(row['customerName'])),
          onTap: () => context.push('/tasks/${row['taskId']}')),
    ]));
  }
}
