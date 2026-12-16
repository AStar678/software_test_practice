import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_grants_page.dart';
import 'crm_labels.dart';
import 'crm_profile_dialog.dart';

List<Map<String, Object?>> crmRows(Object? value) => value is List
    ? [for (final row in value) if (row is Map) Map<String, Object?>.from(row)]
    : const [];
String crmText(Object? value) => value?.toString() ?? '';
Map<String, Object?> crmMap(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : const {};

class CrmCustomerListController {
  Object? owner;
  Future<void> Function()? create;
  void Function()? reload;
}

class CrmWorkspacePage extends ConsumerStatefulWidget {
  const CrmWorkspacePage({super.key, this.section});
  final String? section;

  @override
  ConsumerState<CrmWorkspacePage> createState() => _CrmWorkspacePageState();
}

class _CrmWorkspacePageState extends ConsumerState<CrmWorkspacePage>
    with WidgetsBindingObserver {
  String customerQuery = '';
  String customerFilter = 'all';
  final customerStorage = PageStorageBucket();
  final listController = CrmCustomerListController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(crmSummaryProvider);
      listController.reload?.call();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final epoch = ref.watch(accountEpochProvider);
    final authority = ref.watch(crmSummaryViewProvider);
    return authority.when(
      // 5 秒轮询只重读权限；保留当前视图，只有首次进入才显示加载态。
      skipLoadingOnRefresh: true,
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
        final section = widget.section ?? 'customers';
        final allowed = summary['entryVisible'] == true && switch (section) {
          'customers' => canBrowse,
          'grants' || 'activeGrants' => founder,
          _ => false,
        };
        if (!allowed) {
          return const PandoraPage(title: '客户管理', showBack: true,
              child: EmptyView(message: '当前账号无权访问此页面'));
        }
        if (section == 'grants' || section == 'activeGrants') {
          return CrmGrantsView(key: ValueKey(epoch), current: section == 'activeGrants');
        }
        return PandoraPage(
          title: '客户管理',
          showBack: true,
          actions: [
            if (founder) IconButton(
              tooltip: '新建客户',
              icon: const Icon(Icons.add),
              onPressed: () => listController.create?.call(),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              icon: const Icon(Icons.more_vert),
              onSelected: (action) {
                switch (action) {
                  case 'grant':
                    context.push('/business/grants');
                  case 'active':
                    context.push('/business/grants/current');
                  case 'refresh':
                    ref.invalidate(crmSummaryProvider);
                    listController.reload?.call();
                }
              },
              itemBuilder: (context) => [
                if (founder) ...[
                  const PopupMenuItem(value: 'grant', child: Text('给予授权')),
                  const PopupMenuItem(value: 'active', child: Text('当前生效授权')),
                ],
                const PopupMenuItem(value: 'refresh', child: Text('刷新')),
              ],
            ),
          ],
          child: PageStorage(bucket: customerStorage, child: CrmCustomerList(
              key: ValueKey(epoch),
              controller: listController,
              summary: summary,
              initialQuery: customerQuery,
              initialFilter: customerFilter,
              onStateChanged: (query, filter) {
                customerQuery = query;
                customerFilter = filter;
              },
            )),
        );
      },
    );
  }
}

class CrmCustomerList extends ConsumerStatefulWidget {
  const CrmCustomerList({super.key, required this.controller, required this.summary,
      required this.initialQuery, required this.initialFilter,
      required this.onStateChanged});
  final CrmCustomerListController controller;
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
  String _submittedQuery = '';

  static bool _nameVisible(Set<String>? scope, Map<String, Object?> row) =>
      scope == null || scope.contains(crmText(row['id']));

  @override
  void initState() {
    super.initState();
    search = TextEditingController(text: widget.initialQuery);
    filter = widget.initialFilter == 'active' ? 'active' : 'all';
    widget.controller.owner = this;
    widget.controller.create = create;
    widget.controller.reload = () => load(keepRows: true);
    unawaited(load());
  }

  @override
  void dispose() {
    request++;
    if (widget.controller.owner == this) {
      widget.controller.owner = null;
      widget.controller.create = null;
      widget.controller.reload = null;
    }
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool keepRows = false, String? query}) async {
    widget.onStateChanged(search.text, filter);
    final ticket = ++request;
    final epoch = ref.read(accountEpochProvider);
    final selectedQuery = query ?? search.text.trim();
    final searchScope = selectedQuery.isEmpty ? null : ref.read(crmCustomerSearchScopeProvider);
    bool current() => mounted && ticket == request &&
        epoch == ref.read(accountEpochProvider) &&
        (selectedQuery.isEmpty || setEquals(searchScope, ref.read(crmCustomerSearchScopeProvider)));
    final selectedFilter = filter;
    setState(() {
      loading = true;
      error = null;
      if (!keepRows || selectedQuery != _submittedQuery) rows = const [];
      _submittedQuery = selectedQuery;
    });
    try {
      final api = ref.read(crmApiProvider);
      final result = <Map<String, Object?>>[];
      await for (final page in api.pages('/customers', {
        'q': selectedQuery,
        if (selectedFilter == 'active') 'active': 'true',
      })) {
        if (!current()) return;
        result.addAll(crmRows(page['items']));
      }
      if (!current()) return;
      final scope = ref.read(crmCustomerNameScopeProvider);
      setState(() {
        rows = result.where((row) => _nameVisible(scope, row)).toList();
        loading = false;
      });
    } catch (caught) {
      if (!current()) return;
      setState(() { error = caught; loading = false; rows = const []; });
    }
  }

  void _reloadForAuthorityChange() {
    final ticket = ++request;
    scheduleMicrotask(() {
      if (mounted && ticket == request) {
        unawaited(load(keepRows: true, query: _submittedQuery));
      }
    });
  }

  Future<void> create() async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => const CrmProfileDialog(
        fields: {'kind', 'name', 'phone', 'email', 'profileSource', 'remarks'}),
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
      await load(keepRows: true);
      if (mounted) await context.push('/business/customers/${result['id']}');
    } catch (caught) {
      if (mounted) setState(() => error = caught);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(crmGrantClockProvider).value;
    final scope = ref.watch(crmCustomerNameScopeProvider);
    ref.listen(crmCustomerNameScopeProvider, (previous, next) {
      if (setEquals(previous, next)) return;
      rows = rows.where((row) => _nameVisible(next, row)).toList();
      _reloadForAuthorityChange();
    });
    ref.listen(crmCustomerSearchScopeProvider, (previous, next) {
      if (_submittedQuery.isEmpty || setEquals(previous, next)) return;
      rows = const [];
      _reloadForAuthorityChange();
    });
    final visibleRows = rows.where((row) => _nameVisible(scope, row)).toList();
    return Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: Column(children: [
      TextField(
        controller: search,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => load(),
        decoration: InputDecoration(
          labelText: '搜索客户名称或联系方式',
          prefixIcon: IconButton(
            tooltip: '搜索',
            icon: const Icon(Icons.search),
            onPressed: load,
          ),
          suffixIcon: search.text.isEmpty ? null : IconButton(
            tooltip: '清除',
            icon: const Icon(Icons.clear),
            onPressed: () {
              search.clear();
              setState(() {});
              unawaited(load());
            },
          ),
        ),
      ),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        showSelectedIcon: false,
        expandedInsets: EdgeInsets.zero,
        segments: const [
          ButtonSegment(value: 'all', label: Center(child: Text('全部'))),
          ButtonSegment(value: 'active', label: Center(child: Text('活跃中'))),
        ],
        selected: {filter},
        onSelectionChanged: (selection) {
          final value = selection.first;
          if (value == filter) return;
          setState(() => filter = value);
          unawaited(load());
        },
      ),
    ])),
    if (loading && visibleRows.isNotEmpty) const LinearProgressIndicator(),
    Expanded(child: loading && visibleRows.isEmpty ? const LoadingView(label: '正在读取客户')
        : error != null ? ErrorView(error: error!, onRetry: load)
        : RefreshIndicator(onRefresh: () => load(keepRows: true), child: ListView.builder(
            key: const PageStorageKey('crm-customer-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: visibleRows.isEmpty ? 1 : visibleRows.length,
            itemBuilder: (context, index) {
              if (visibleRows.isEmpty) return const ListTile(title: Text('暂无可见客户'));
              final row = visibleRows[index];
              final kind = crmReadableProfileFields(
                  widget.summary, crmText(row['id']), now).contains('kind')
                  ? crmText(row['kind'])
                  : '';
              final title = kind.isEmpty
                  ? crmText(row['name'])
                  : '${crmText(row['name'])} · ${crmKindLabel(kind)}';
              return ListTile(
                title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  if (!_nameVisible(ref.read(crmCustomerNameScopeProvider), row)) return;
                  await context.push('/business/customers/${row['id']}');
                  if (mounted) unawaited(load(keepRows: true));
                },
              );
            },
          ))),
  ]);
  }
}
