import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_customer_sort.dart';
import 'crm_grants_page.dart';
import 'crm_labels.dart';
import 'crm_profile_dialog.dart';

List<Map<String, Object?>> crmRows(Object? value) => value is List
    ? [
        for (final row in value)
          if (row is Map) Map<String, Object?>.from(row),
      ]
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
      loading: () => const PandoraPage(
        title: '客户管理',
        showBack: true,
        child: LoadingView(label: '正在检查客户权限'),
      ),
      error: (error, _) => PandoraPage(
        title: '客户管理',
        showBack: true,
        child: ErrorView(
          error: error,
          onRetry: () => ref.invalidate(crmSummaryProvider),
        ),
      ),
      data: (summary) {
        final founder = summary['founder'] == true;
        final scope = crmMap(summary['customerScope']);
        final canBrowse =
            founder ||
            scope['all'] == true ||
            (scope['customerIds'] is List &&
                (scope['customerIds'] as List).isNotEmpty);
        final section = widget.section ?? 'customers';
        final allowed =
            summary['entryVisible'] == true &&
            switch (section) {
          'customers' => canBrowse,
          'grants' || 'activeGrants' => founder,
          _ => false,
        };
        if (!allowed) {
          return const PandoraPage(
            title: '客户管理',
            showBack: true,
            child: EmptyView(message: '当前账号无权访问此页面'),
          );
        }
        if (section == 'grants' || section == 'activeGrants') {
          return CrmGrantsView(
            key: ValueKey(epoch),
            current: section == 'activeGrants',
          );
        }
        return PandoraPage(
          title: '客户管理',
          showBack: true,
          actions: [
            if (founder)
              IconButton(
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
          child: PageStorage(
            bucket: customerStorage,
            child: CrmCustomerList(
              key: ValueKey(epoch),
              controller: listController,
              summary: summary,
              initialQuery: customerQuery,
              initialFilter: customerFilter,
              onStateChanged: (query, filter) {
                customerQuery = query;
                customerFilter = filter;
              },
            ),
          ),
        );
      },
    );
  }
}

class CrmCustomerList extends ConsumerStatefulWidget {
  const CrmCustomerList({
    super.key,
    required this.controller,
    required this.summary,
    required this.initialQuery,
    required this.initialFilter,
    required this.onStateChanged,
  });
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
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _groupKeys = {
    for (final initial in crmCustomerInitials) initial: GlobalKey(),
  };
  String? _activeInitial;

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
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> load({bool keepRows = false, String? query}) async {
    widget.onStateChanged(search.text, filter);
    final ticket = ++request;
    final epoch = ref.read(accountEpochProvider);
    final selectedQuery = query ?? search.text.trim();
    final searchScope = selectedQuery.isEmpty
        ? null
        : ref.read(crmCustomerSearchScopeProvider);
    bool current() =>
        mounted &&
        ticket == request &&
        epoch == ref.read(accountEpochProvider) &&
        (selectedQuery.isEmpty ||
            setEquals(searchScope, ref.read(crmCustomerSearchScopeProvider)));
    final selectedFilter = filter;
    setState(() {
      loading = true;
      error = null;
      if (!keepRows || selectedQuery != _submittedQuery) {
        rows = const [];
        _activeInitial = null;
      }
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
      final visible = result.where((row) => _nameVisible(scope, row)).toList();
      setState(() {
        rows = visible;
        loading = false;
        if (_activeInitial != null &&
            !crmGroupCustomers(visible)
                .any((group) => group.initial == _activeInitial)) {
          _activeInitial = null;
        }
      });
    } catch (caught) {
      if (!current()) return;
      setState(() {
        error = caught;
        loading = false;
        rows = const [];
        _activeInitial = null;
      });
    }
  }

  void _selectInitial(String letter, {required bool animate}) {
    final visible = rows
        .where(
          (row) => _nameVisible(ref.read(crmCustomerNameScopeProvider), row),
        )
        .toList();
    final exists = crmGroupCustomers(visible)
        .any((group) => group.initial == letter);
    setState(() => _activeInitial = letter);
    if (!exists) return;
    final target = _groupKeys[letter]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0,
      duration: animate ? const Duration(milliseconds: 180) : Duration.zero,
      curve: Curves.easeOut,
    );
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
    String? id;
    final epoch = ref.read(accountEpochProvider);
    Future<void> save(Map<String, Object?> values) async {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      final keys = ref.read(operationKeysProvider);
      const scope = 'crm-customer:create';
      final key = keys.keyFor(
        scope: scope,
        method: 'POST',
        path: '/crm/customers',
        body: values,
      );

      final result = await ref
          .read(crmApiProvider)
          .write('POST', '/customers', values, key);
      keys.complete(scope);
      id = result['id']?.toString();
    }

    await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => CrmProfileDialog(
        onSave: save,
        fields: const {
          'kind',
          'name',
          'phone',
          'email',
          'profileSource',
          'remarks',
        },
      ),
    );
    if (!mounted || id == null || epoch != ref.read(accountEpochProvider)) {
      return;
    }
    await load(keepRows: true);
    if (mounted) await context.push('/business/customers/$id');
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
    final groups = crmGroupCustomers(visibleRows);
    final available = {for (final group in groups) group.initial};
    final active = _activeInitial;
    final showIndex = !(loading && visibleRows.isEmpty) && error == null;

    Widget scrollable() {
      if (visibleRows.isEmpty) {
        return ListView(
          key: const PageStorageKey('crm-customer-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 160),
            Center(child: Text('暂无可见客户')),
          ],
        );
      }
      return SingleChildScrollView(
        key: const PageStorageKey('crm-customer-list'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(right: 34, bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final group in groups) ...[
              Padding(
                key: _groupKeys[group.initial],
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 2),
                child: Semantics(
                  header: true,
                  child: Text(
                    group.initial,
                    key: ValueKey('crm-group-label-${group.initial}'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              for (final row in group.rows) customerTile(row, now),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(
            children: [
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
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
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
                  ButtonSegment(
                    value: 'all',
                    label: Center(child: Text('全部')),
                  ),
                  ButtonSegment(
                    value: 'active',
                    label: Center(child: Text('活跃中')),
                  ),
        ],
        selected: {filter},
        onSelectionChanged: (selection) {
          final value = selection.first;
          if (value == filter) return;
          setState(() => filter = value);
          unawaited(load());
        },
      ),
            ],
          ),
        ),
    if (loading && visibleRows.isNotEmpty) const LinearProgressIndicator(),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: loading && visibleRows.isEmpty
                    ? const LoadingView(label: '正在读取客户')
                    : error != null
                    ? ErrorView(error: error!, onRetry: load)
                    : RefreshIndicator(
                        onRefresh: () => load(keepRows: true),
                        child: scrollable(),
                      ),
              ),
              if (showIndex)
                Positioned(
                  right: 0,
                  top: 4,
                  bottom: 4,
                  child: _CrmInitialIndex(
                    available: available,
                    active: active,
                    onSelected: (letter, animate) =>
                        _selectInitial(letter, animate: animate),
                  ),
                ),
              if (showIndex && active != null)
                Positioned(
                  top: 4,
                  left: 0,
                  right: 36,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        key: const ValueKey('crm-initial-feedback'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          available.contains(active) ? active : '$active 暂无客户',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget customerTile(Map<String, Object?> row, DateTime? now) {
    final kind =
        crmReadableProfileFields(
          widget.summary,
          crmText(row['id']),
          now,
        ).contains('kind')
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
  }
}

class _CrmInitialIndex extends StatefulWidget {
  const _CrmInitialIndex({
    required this.available,
    required this.active,
    required this.onSelected,
  });

  final Set<String> available;
  final String? active;
  final void Function(String letter, bool animate) onSelected;

  @override
  State<_CrmInitialIndex> createState() => _CrmInitialIndexState();
}

class _CrmInitialIndexState extends State<_CrmInitialIndex> {
  String? _dragLetter;

  void _update(Offset localPosition, double height, bool animate) {
    if (height <= 0 || !localPosition.dy.isFinite) return;
    final slot = height / crmCustomerInitials.length;
    final index = (localPosition.dy / slot).floor().clamp(
      0,
      crmCustomerInitials.length - 1,
    );
    final letter = crmCustomerInitials[index];
    widget.onSelected(letter, animate);
  }

  void _drag(Offset localPosition, double height) {
    if (height <= 0 || !localPosition.dy.isFinite) return;
    final slot = height / crmCustomerInitials.length;
    final index = (localPosition.dy / slot).floor().clamp(
      0,
      crmCustomerInitials.length - 1,
    );
    final letter = crmCustomerInitials[index];
    if (letter == _dragLetter) return;
    _dragLetter = letter;
    widget.onSelected(letter, false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        return GestureDetector(
          key: const ValueKey('crm-initial-index'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => _update(details.localPosition, height, true),
          onVerticalDragStart: (details) =>
              _drag(details.localPosition, height),
          onVerticalDragUpdate: (details) =>
              _drag(details.localPosition, height),
          onVerticalDragEnd: (_) => _dragLetter = null,
          onVerticalDragCancel: () => _dragLetter = null,
          child: SizedBox(
            width: 30,
            child: Column(
              children: [
                for (final letter in crmCustomerInitials)
                  Expanded(
                    child: Semantics(
                      label: widget.available.contains(letter)
                          ? letter
                          : '$letter 暂无客户',
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                            key: ValueKey('crm-index-$letter'),
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: widget.active == letter
                                ? BoxDecoration(
                                    color: scheme.primary,
                                    shape: BoxShape.circle,
                                  )
                                : null,
                            child: Text(
                              letter,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: widget.active == letter
                                        ? scheme.onPrimary
                                        : widget.available.contains(letter)
                                        ? scheme.onSurfaceVariant
                                        : scheme.onSurface.withValues(
                                            alpha: 0.24,
                                          ),
                                    fontWeight: widget.active == letter
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
            },
    );
  }
}
