import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/company/company_date.dart';
import '../../core/company/company_time.dart';
import '../../core/errors/app_error.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import '../people/domain/person_summary.dart';
import '../tasks/presentation/assignee_picker.dart';
import 'crm_labels.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

class CrmGrantsView extends ConsumerStatefulWidget {
  const CrmGrantsView({super.key, this.current = false});
  final bool current;
  @override
  ConsumerState<CrmGrantsView> createState() => _CrmGrantsViewState();
}

class _CrmGrantsViewState extends ConsumerState<CrmGrantsView>
    with WidgetsBindingObserver {
  Map<String, Object?>? data;
  Object? error;
  bool saveError = false;
  bool busy = false;
  bool get current => widget.current;
  int step = 1;
  Timer? refreshTimer;
  int loadRequest = 0;
  final serverClock = Stopwatch();
  int customerRequest = 0;
  bool searchingCustomers = false;
  List<Map<String, Object?>> customerResults = const [];
  String customerQuery = '';
  List<PersonSummary> selectedEmployees = [];
  List<PersonSummary> employeeFilter = [];
  String currentCustomerQuery = '';
  Map<String, Object?>? customer;
  String category = 'profile';
  String? sourceKey;
  String? fieldKey;
  final Set<String> selectedActions = {'read'};
  DateTime? effective;
  DateTime? expires;
  bool includeName = false;

  static const _categories = <String>[
    'profile',
    'contact',
    'source',
    'customer_task',
    'follow_up',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    final request = ++loadRequest;
    try {
      final response = await ref
          .read(crmApiProvider)
          .get('/grants', current ? {'activeOnly': 'true'} : const {});
      if (!mounted || request != loadRequest) return;
      serverClock
        ..reset()
        ..start();
      setState(() {
        data = response;
        error = null;
        saveError = false;
      });
      if (current) {
        refreshTimer?.cancel();
        final now =
            DateTime.tryParse(crmText(response['serverNow'])) ?? DateTime.now();
        var interval = const Duration(seconds: 5);
        final expired = <Object?>[];
        for (final row in items) {
          final end = DateTime.tryParse(crmText(row['expiresAt']));
          if (end != null &&
              end.isAfter(now) &&
              end.difference(now) < interval) {
            interval = end.difference(now);
          }
        }
        for (final row in items) {
          final end = DateTime.tryParse(crmText(row['expiresAt']));
          if (end != null && !end.isAfter(now.add(interval))) {
            expired.add(row['id']);
          }
        }
        refreshTimer = Timer(interval, () {
          setState(
            () => data = {
              ...?data,
              'items': items
                  .where((row) => !expired.contains(row['id']))
                  .toList(),
            },
          );
          unawaited(load());
        });
      }
    } catch (caught) {
      if (mounted && request == loadRequest) {
        setState(() {
          error = caught;
          data = null;
          saveError = false;
        });
      }
    }
  }

  List<Map<String, Object?>> get employees => crmRows(data?['employees']);
  List<Map<String, Object?>> get sources => crmRows(data?['sources']);
  List<Map<String, Object?>> get items => crmRows(data?['items']);

  List<Map<String, Object?>> get fields => switch (category) {
    'profile' => crmRows(data?['profileFields']),
    'contact' => crmRows(data?['contactFields']),
    'source' => crmRows(
      crmRows(
        sources.firstWhere(
          (source) => source['key'] == sourceKey,
          orElse: () => const {},
        )['fields'],
      ),
    ),
    _ => const [],
  };

  Future<void> loadCustomers(String query) async {
    final request = ++customerRequest;
    setState(() {
      customerQuery = query;
      searchingCustomers = true;
      error = null;
    });
    try {
      final results = <Map<String, Object?>>[];
      await for (final page in ref.read(crmApiProvider).pages('/customers', {
        'q': query.trim(),
      })) {
        if (!mounted || request != customerRequest) return;
        results.addAll(crmRows(page['items']));
      }
      if (!mounted || request != customerRequest) return;
      setState(() {
        customerResults = results;
        searchingCustomers = false;
      });
    } catch (caught) {
      if (!mounted || request != customerRequest) return;
      setState(() {
        customerResults = const [];
        searchingCustomers = false;
        error = caught;
      });
    }
  }

  Future<void> pickDateTime(bool from) async {
    final zone = ref.read(companyTimeZoneProvider);
    final now = DateTime.now().toUtc();
    final choice = await showModalBottomSheet<_GrantTimeChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _GrantTimeSheet(
        zone: zone,
        from: from,
        initial: from ? effective : expires,
        base: from ? now : (effective ?? now),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      if (from) {
        effective = choice.value;
      } else {
        expires = choice.value;
      }
      if (saveError) {
        saveError = false;
        error = null;
      }
    });
  }

  Future<void> grant() async {
    if (busy || selectedEmployees.isEmpty || selectedActions.isEmpty) return;
    if (category == 'source' && sourceKey == null) {
      setState(() {
        busy = false;
        saveError = true;
        error = _validation('请选择信息来源');
      });
      return;
    }
    if (expires != null && !expires!.isAfter(effective ?? _serverNow())) {
      setState(() {
        busy = false;
        saveError = true;
        error = _validation('到期时间必须晚于生效时间');
      });
      return;
    }
    if (needsName &&
        !includeName &&
        !selectedEmployees.every(_nameCoveredByExisting)) {
      setState(() {
        busy = false;
        saveError = true;
        error = _validation('请同时授予覆盖同一客户范围和期限的客户名称查看权');
      });
      return;
    }
    setState(() {
      busy = true;
      saveError = false;
      error = null;
    });
    try {
      final body = <String, Object?>{
        'category': category,
        if (customer != null) 'customerId': customer!['id'],
        if (category == 'source' && sourceKey != null) 'sourceKey': sourceKey,
        if (fieldKey != null &&
            category != 'customer_task' &&
            category != 'follow_up')
          'fieldKey': fieldKey,
        if (effective != null) 'effectiveFrom': effective!.toIso8601String(),
        if (expires != null) 'expiresAt': expires!.toIso8601String(),
      };
      final grants = <Map<String, Object?>>[
        for (final employee in selectedEmployees) ...[
          if (includeName && needsName)
            {
              ...body,
              'employeeId': employee.id,
              'category': 'profile',
              'action': 'read',
              'fieldKey': 'name',
              'supplementName': true,
            }..remove('sourceKey'),
          for (final action in availableActions.where(selectedActions.contains))
            {...body, 'employeeId': employee.id, 'action': action},
        ],
      ];
      if (grants.length > 600) throw _validation('单次最多提交 600 条授权，请减少员工数量');
      final input = <String, Object?>{'grants': grants};
      final keys = ref.read(operationKeysProvider);
      final key = keys.keyFor(
        scope: 'crm-grant',
        method: 'PUT',
        path: '/crm/grants',
        body: input.cast<String, Object?>(),
      );
      await ref.read(crmApiProvider).write('PUT', '/grants', input, key);
      keys.complete('crm-grant');
      if (!mounted) return;
      setState(() {
        busy = false;
        saveError = false;
        error = null;
        step = 1;
        selectedEmployees = [];
        selectedActions
          ..clear()
          ..add('read');
        customer = null;
        includeName = false;
      });
      ref.invalidate(crmSummaryProvider);
      await load();
      if (mounted) showSnack(context, '授权已保存');
    } catch (caught) {
      if (mounted) {
        setState(() {
          busy = false;
          saveError = true;
          error = caught;
        });
      }
    }
  }

  Future<void> revoke(String id) async {
    ++loadRequest;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(crmApiProvider)
          .write(
            'DELETE',
            '/grants/$id',
            const {},
            'crm-revoke-${DateTime.now().microsecondsSinceEpoch}',
          );
      ref.invalidate(crmSummaryProvider);
      await load();
      if (mounted) setState(() => busy = false);
    } catch (caught) {
      if (mounted) {
        setState(() {
          busy = false;
          error = caught;
          saveError = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final zone = ref.watch(companyTimeZoneProvider);
    String formatTime(Object? value, String fallback) {
      final instant = DateTime.tryParse(crmText(value));
      return instant == null ? fallback : zone.formatDateTime(instant);
    }

    if (data == null && error == null) {
      return PandoraPage(
        title: current ? '当前生效授权' : '给予授权',
        showBack: true,
        child: const LoadingView(),
      );
    }
    if (!current) {
      Widget stage(
        String title,
        Widget body, {
        VoidCallback? back,
        Widget? footer,
      }) => PandoraPage(
        title: title,
        showBack: true,
        onBack: back,
        footer: footer,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null && !saveError)
              ErrorView(error: error!, onRetry: load),
            body,
          ],
        ),
      );
      return NavigatorPopHandler<Object?>(
        enabled: step > 1,
        onPopWithResult: (_) => setState(() => step--),
        child: Navigator(
          onDidRemovePage: (_) {},
          pages: [
            MaterialPage(
              key: const ValueKey('employee'),
              child: stage(
                '选择员工',
                _employeeStep(),
                back: () => Navigator.of(context).maybePop(),
                footer: _employeeFooter(),
              ),
            ),
            if (step >= 2)
              MaterialPage(
                key: const ValueKey('customer'),
                child: stage(
                  '选择客户',
                  _customerStep(),
                  back: () => setState(() => step = 1),
                ),
              ),
            if (step >= 3)
              MaterialPage(
                key: const ValueKey('options'),
                child: stage(
                  '给予授权',
                  _optionsStep(),
                  back: () => setState(() => step = 2),
                  footer: _optionsFooter(),
                ),
              ),
          ],
        ),
      );
    }
    return PandoraPage(
      title: '当前生效授权',
      showBack: true,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) ErrorView(error: error!, onRetry: load),
          if (busy) const LinearProgressIndicator(),
          ExpansionTile(
            title: Text(
              employeeFilter.isEmpty
                  ? '按员工筛选'
                  : '按员工筛选（${employeeFilter.length} 人）',
            ),
            children: [
              AssigneePicker(
                candidates: people,
                selected: employeeFilter,
                showOrder: false,
                allowReorder: false,
                selectedLabel: '已选员工',
                onChanged: (selected) =>
                    setState(() => employeeFilter = selected),
              ),
            ],
          ),
          TextField(
            decoration: const InputDecoration(labelText: '按客户筛选'),
            onChanged: (value) => setState(() => currentCustomerQuery = value),
          ),
          ..._currentGroups(formatTime),
        ],
      ),
    );
  }

  List<Widget> _currentGroups(String Function(Object?, String) formatTime) {
    final selectedIds = employeeFilter.map((person) => person.id).toSet();
    final query = currentCustomerQuery.trim().toLowerCase();
    final matchesCustomer = crmRows(data?['customers'])
        .any((row) => crmText(row['name']).toLowerCase().contains(query));
    final groups = <String, List<Map<String, Object?>>>{};
    for (final row in items) {
      final employeeId = crmText(row['employeeId']);
      final name = row['allCustomers'] == true
          ? '全公司客户'
          : crmText(row['customerName']);
      if (row['active'] != true ||
          (selectedIds.isNotEmpty && !selectedIds.contains(employeeId)) ||
          (query.isNotEmpty &&
              !name.toLowerCase().contains(query) &&
              !(row['allCustomers'] == true && matchesCustomer))) {
        continue;
      }
      groups.putIfAbsent(employeeId, () => []).add(row);
    }
    if (groups.isEmpty) return [const EmptyView(message: '暂无当前生效授权')];
    final ordered = assigneeTreeOrder(people);
    final byId = {for (final person in ordered) person.id: person};
    final ids = [
      ...ordered.map((person) => person.id).where(groups.containsKey),
      ...groups.keys.where((id) => !byId.containsKey(id)),
    ];
    String customerName(Map<String, Object?> row) =>
        crmText(row['customerName']).isEmpty
        ? '全公司客户'
        : crmText(row['customerName']);
    int compare(Map<String, Object?> a, Map<String, Object?> b) {
      for (final key in <String Function(Map<String, Object?>)>[
        customerName,
        (row) => crmText(row['category']),
        _grantLabel,
        (row) => crmLabel(row['action']),
        (row) => crmText(row['id']),
      ]) {
        final order = key(a).compareTo(key(b));
        if (order != 0) return order;
      }
      return 0;
    }

    return [
      for (final id in ids) ...[
        if (id != ids.first) const Divider(height: 32, thickness: 2),
        Padding(
          key: ValueKey('crm-grant-employee-$id'),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            [
              byId[id]?.displayName ??
                  crmText(groups[id]!.first['employeeName']),
              byId[id]?.positionPath ?? '',
            ].where((value) => value.isNotEmpty).join(' · '),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final (index, row) in (groups[id]!..sort(compare)).indexed) ...[
          if (index > 0) const Divider(height: 1),
          ListTile(
            title: Text('${customerName(row)} · ${crmLabel(row['category'])}'),
            subtitle: Text(
              '${_grantLabel(row)} · ${crmLabel(row['action'])} · '
              '${formatTime(row['effectiveFrom'], '立即生效')} — ${formatTime(row['expiresAt'], '长期')}',
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '撤销',
              onPressed: busy ? null : () => revoke(crmText(row['id'])),
            ),
          ),
        ],
      ],
    ];
  }

  String _grantLabel(Map<String, Object?> row) {
    final source = sources.firstWhere(
      (item) => item['key'] == row['sourceKey'],
      orElse: () => const {},
    );
    final fields = switch (row['category']) {
      'profile' => crmRows(data?['profileFields']),
      'contact' => crmRows(data?['contactFields']),
      'source' => crmRows(source['fields']),
      _ => const <Map<String, Object?>>[],
    };
    final field = fields.firstWhere(
      (field) => field['key'] == row['fieldKey'],
      orElse: () => const {},
    );
    final label = crmText(row['fieldKey']).isEmpty
        ? '整个记录集合'
        : crmText(field['label']);
    return [
      crmText(source['name']),
      label.isEmpty ? '资料字段' : label,
    ].where((value) => value.isNotEmpty).join(' · ');
  }

  List<PersonSummary> get people =>
      employees.map(PersonSummary.fromJson).toList();

  Widget _employeeStep() => AssigneePicker(
    candidates: people,
    selected: selectedEmployees,
    showOrder: false,
    allowReorder: false,
    selectedLabel: '已选员工',
    onChanged: (people) => setState(() => selectedEmployees = people),
  );

  Widget _employeeFooter() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: selectedEmployees.isEmpty
            ? null
            : () {
                setState(() => step = 2);
                unawaited(loadCustomers(customerQuery));
              },
        child: const Text('下一步'),
      ),
    ),
  );

  Widget _customerStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: customerQuery,
          decoration: InputDecoration(
            labelText: '搜索客户',
            suffixIcon: IconButton(
              tooltip: '搜索',
              icon: const Icon(Icons.search),
              onPressed: () => loadCustomers(customerQuery),
            ),
          ),
          onChanged: (value) => customerQuery = value,
          onFieldSubmitted: loadCustomers,
        ),
        if (searchingCustomers) const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const Icon(Icons.apartment_outlined),
            title: const Text('全公司客户'),
            subtitle: const Text('不限定客户，覆盖全部客户'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              customer = null;
              step = 3;
            }),
          ),
        ),
        for (final row in customerResults)
          ListTile(
            title: Text(crmText(row['name'])),
            subtitle: Text(
              [
                crmKindLabel(crmText(row['kind'])),
                crmText(row['phone']),
                crmText(row['email']),
                crmText(row['profileSource']),
              ].where((value) => value.isNotEmpty).join(' · '),
            ),
            selected: customer?['id'] == row['id'],
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              customer = row;
              step = 3;
            }),
          ),
        if (!searchingCustomers && customerResults.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('没有找到匹配的客户')),
          ),
      ],
    );
  }

  bool get needsName {
    if (category != 'profile') return true;
    final key = fieldKey;
    return key != null && key.isNotEmpty && key != 'name';
  }

  ApiException _validation(String message) => ApiException(
    kind: ApiErrorKind.validation,
    message: message,
    statusCode: 400,
  );

  DateTime _serverNow() {
    return DateTime.tryParse(crmText(data?['serverNow']))
            ?.toUtc()
            .add(serverClock.elapsed) ??
        DateTime.now().toUtc();
  }

  bool _nameCoveredByExisting(PersonSummary employee) {
    final targetEmployee = employee.id;
    final targetCustomer = customer?['id']?.toString();
    final from = (effective ?? _serverNow()).toUtc();
    final to = expires?.toUtc();
    final intervals = <(DateTime, DateTime?)>[];
    for (final row in items) {
      if (row['employeeId'] != targetEmployee ||
          row['category'] != 'profile' ||
          row['action'] != 'read') {
        continue;
      }
      final field = crmText(row['fieldKey']);
      if (field.isNotEmpty && field != 'name') {
        continue;
      }
      final rowCustomer = row['customerId']?.toString();
      if (targetCustomer == null) {
        if (row['allCustomers'] != true) {
          continue;
        }
      } else if (row['allCustomers'] != true && rowCustomer != targetCustomer) {
        continue;
      }
      final start = DateTime.tryParse(crmText(row['effectiveFrom']));
      if (start == null) continue;
      final end = DateTime.tryParse(crmText(row['expiresAt']));
      intervals.add((start.toUtc(), end?.toUtc()));
    }
    intervals.sort((a, b) => a.$1.compareTo(b.$1));
    var cursor = from;
    for (final interval in intervals) {
      if (interval.$2 != null && !interval.$2!.isAfter(cursor)) continue;
      if (interval.$1.isAfter(cursor)) {
        return to != null && !cursor.isBefore(to);
      }
      if (interval.$2 == null) return true;
      if (interval.$2!.isAfter(cursor)) cursor = interval.$2!;
      if (to != null && !cursor.isBefore(to)) return true;
    }
    return false;
  }

  List<String> get availableActions =>
      category == 'follow_up' ? const ['read', 'create'] : const ['read'];

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _summaryCard() {
    final customerName = customer == null
        ? '全公司客户'
        : crmText(customer!['name']);
    return _sectionCard(
      title: '授权对象',
      icon: Icons.people_outline,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final person in selectedEmployees)
              Chip(
                label: Text(
                  [
                    person.displayName,
                    person.positionPath,
                  ].where((value) => value.isNotEmpty).join(' · '),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.apartment_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('客户：$customerName')),
          ],
        ),
      ],
    );
  }

  Widget _validityCard(CompanyTimeZone zone) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final invalidRange =
        expires != null &&
        effective != null &&
        !expires!.isAfter(effective!);
    return _sectionCard(
      title: '有效期',
      icon: Icons.event_available_outlined,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          title: Text('生效时间（${zone.name}）'),
          subtitle: Text(
            effective == null ? '立即生效' : zone.formatDateTime(effective!),
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (effective != null)
                IconButton(
                  tooltip: '立即生效',
                  icon: const Icon(Icons.close),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          effective = null;
                          if (saveError) {
                            saveError = false;
                            error = null;
                          }
                        }),
                ),
              TextButton(
                onPressed: busy ? null : () => pickDateTime(true),
                child: const Text('选择'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          title: Text('到期时间（${zone.name}）'),
          subtitle: Text(
            expires == null ? '长期有效' : zone.formatDateTime(expires!),
            style: textTheme.bodyMedium?.copyWith(
              color: invalidRange ? scheme.error : scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (expires != null)
                IconButton(
                  tooltip: '长期有效',
                  icon: const Icon(Icons.close),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          expires = null;
                          if (saveError) {
                            saveError = false;
                            error = null;
                          }
                        }),
                ),
              TextButton(
                onPressed: busy ? null : () => pickDateTime(false),
                child: const Text('选择'),
              ),
            ],
          ),
        ),
        if (invalidRange) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '到期时间必须晚于生效时间',
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _optionsStep() {
    final zone = ref.watch(companyTimeZoneProvider);
    final activeCategory = _categories.contains(category)
        ? category
        : 'profile';
    final fieldOptions = fields;
    final fieldValue =
        fieldOptions.any((field) => crmText(field['key']) == fieldKey)
        ? (fieldKey ?? '')
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _summaryCard(),
        const SizedBox(height: 12),
        _sectionCard(
          title: '授权内容',
          icon: Icons.key_outlined,
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey('grant-category-$activeCategory'),
              initialValue: activeCategory,
              isExpanded: true,
              menuMaxHeight: 320,
              decoration: const InputDecoration(labelText: '授权项'),
              items: [
                for (final item in _categories)
                  DropdownMenuItem(
                    value: item,
                    child: Text(crmGrantCategoryLabels[item] ?? item),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() {
                        category = value;
                        sourceKey = null;
                        fieldKey = null;
                        selectedActions
                          ..clear()
                          ..add('read');
                        if (saveError) {
                          saveError = false;
                          error = null;
                        }
                      });
                    },
            ),
            if (activeCategory == 'source') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('grant-source'),
                initialValue: sourceKey,
                isExpanded: true,
                menuMaxHeight: 320,
                decoration: const InputDecoration(labelText: '信息来源'),
                items: [
                  for (final source in sources)
                    DropdownMenuItem(
                      value: crmText(source['key']),
                      child: Text(crmText(source['name'])),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        sourceKey = value;
                        fieldKey = null;
                        if (saveError) {
                          saveError = false;
                          error = null;
                        }
                      }),
              ),
            ],
            if (activeCategory == 'profile' ||
                activeCategory == 'contact' ||
                activeCategory == 'source') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('grant-field-$activeCategory-$sourceKey'),
                initialValue: fieldValue,
                isExpanded: true,
                menuMaxHeight: 320,
                decoration: const InputDecoration(
                  labelText: '字段（不选表示整个记录集合）',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('整个记录集合')),
                  for (final field in fieldOptions)
                    DropdownMenuItem(
                      value: crmText(field['key']),
                      child: Text(
                        crmText(field['label']).isEmpty
                            ? '资料字段'
                            : crmText(field['label']),
                      ),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        fieldKey = value == null || value.isEmpty ? null : value;
                        if (saveError) {
                          saveError = false;
                          error = null;
                        }
                      }),
              ),
            ],
            const SizedBox(height: 4),
            for (final action in availableActions)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: selectedActions.contains(action),
                title: Text(crmGrantActionLabels[action] ?? action),
                onChanged: busy
                    ? null
                    : (checked) => setState(() {
                        if (checked == true) {
                          selectedActions.add(action);
                        } else {
                          selectedActions.remove(action);
                        }
                      }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _validityCard(zone),
        if (needsName) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: CheckboxListTile(
              value: includeName,
              title: const Text('同时授予客户名称查看权'),
              subtitle: Text(
                includeName
                    ? '随本次授权一起提交'
                    : (selectedEmployees.every(_nameCoveredByExisting)
                          ? '已有名称授权可覆盖本次范围和期限'
                          : '本次客户范围和期限需要同时授予客户名称查看权'),
              ),
              onChanged: busy
                  ? null
                  : (value) => setState(() => includeName = value ?? false),
            ),
          ),
        ],
      ],
    );
  }

  Widget _optionsFooter() {
    final scheme = Theme.of(context).colorScheme;
    final validation =
        saveError && error is ApiException && (error as ApiException).isValidation;
    final message = saveError && error != null ? userMessageFor(error!) : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(),
            ),
          if (message != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 20,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!validation)
                          Text(
                            '无法保存',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(color: scheme.onErrorContainer),
                          ),
                        Text(
                          message,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onErrorContainer),
                        ),
                      ],
                    ),
                  ),
                  if (!validation)
                    TextButton(
                      onPressed: busy ? null : grant,
                      child: const Text('重试'),
                    ),
                ],
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: busy || selectedActions.isEmpty ? null : grant,
              child: const Text('保存授权'),
            ),
          ),
        ],
      ),
    );
  }
}

class _GrantTimeChoice {
  const _GrantTimeChoice(this.value);
  final DateTime? value;
}

class _GrantTimePreset {
  const _GrantTimePreset({
    required this.key,
    required this.label,
    this.detail,
    this.value,
    this.clear = false,
  });

  final String key;
  final String label;
  final String? detail;
  final DateTime? value;
  final bool clear;
}

class _GrantTimeSheet extends StatefulWidget {
  const _GrantTimeSheet({
    required this.zone,
    required this.from,
    required this.initial,
    required this.base,
  });

  final CompanyTimeZone zone;
  final bool from;
  final DateTime? initial;
  final DateTime base;

  @override
  State<_GrantTimeSheet> createState() => _GrantTimeSheetState();
}

class _GrantTimeSheetState extends State<_GrantTimeSheet> {
  late DateTime _draftLocal;

  CompanyTimeZone get zone => widget.zone;

  @override
  void initState() {
    super.initState();
    final anchor = zone.toLocal(widget.initial ?? widget.base);
    if (widget.from) {
      final add = 10 - anchor.minute % 10;
      _draftLocal = DateTime(
        anchor.year,
        anchor.month,
        anchor.day,
        anchor.hour,
        anchor.minute,
      ).add(Duration(minutes: add == 10 ? 0 : add));
    } else {
      final next = anchor.add(const Duration(days: 7));
      _draftLocal = DateTime(
        next.year,
        next.month,
        next.day,
        next.hour,
        next.minute,
      );
    }
  }

  DateTime _toUtc(DateTime local) => zone
      .at(
        CompanyDate(local.year, local.month, local.day),
        hour: local.hour,
        minute: local.minute,
      )
      .toUtc();

  String _two(int value) => value.toString().padLeft(2, '0');

  List<_GrantTimePreset> _presets() {
    final nowLocal = zone.toLocal(DateTime.now());
    DateTime utc(DateTime local) => _toUtc(local);
    if (widget.from) {
      final inHour = nowLocal.add(const Duration(hours: 1));
      final tomorrow = DateTime(
        nowLocal.year,
        nowLocal.month,
        nowLocal.day + 1,
        9,
      );
      final week = nowLocal.add(const Duration(days: 7));
      return [
        const _GrantTimePreset(
          key: 'immediate',
          label: '立即生效',
          detail: '保存后立即开始生效',
          clear: true,
        ),
        _GrantTimePreset(
          key: 'one-hour',
          label: '1 小时后',
          detail: zone.formatDateTime(utc(inHour)),
          value: utc(inHour),
        ),
        _GrantTimePreset(
          key: 'tomorrow-morning',
          label: '明天 09:00',
          detail: zone.formatDateTime(utc(tomorrow)),
          value: utc(tomorrow),
        ),
        _GrantTimePreset(
          key: 'seven-days',
          label: '7 天后',
          detail: zone.formatDateTime(utc(week)),
          value: utc(week),
        ),
      ];
    }
    final baseLocal = zone.toLocal(widget.base);
    DateTime addDays(int days) =>
        DateTime(baseLocal.year, baseLocal.month, baseLocal.day + days, baseLocal.hour, baseLocal.minute);
    final oneYear = DateTime(
      baseLocal.year + 1,
      baseLocal.month,
      baseLocal.day,
      baseLocal.hour,
      baseLocal.minute,
    );
    return [
      const _GrantTimePreset(
        key: 'forever',
        label: '长期有效',
        detail: '不设置到期时间',
        clear: true,
      ),
      _GrantTimePreset(
        key: 'one-day',
        label: '1 天后',
        detail: zone.formatDateTime(utc(addDays(1))),
        value: utc(addDays(1)),
      ),
      _GrantTimePreset(
        key: 'seven-days',
        label: '7 天后',
        detail: zone.formatDateTime(utc(addDays(7))),
        value: utc(addDays(7)),
      ),
      _GrantTimePreset(
        key: 'thirty-days',
        label: '30 天后',
        detail: zone.formatDateTime(utc(addDays(30))),
        value: utc(addDays(30)),
      ),
      _GrantTimePreset(
        key: 'ninety-days',
        label: '90 天后',
        detail: zone.formatDateTime(utc(addDays(90))),
        value: utc(addDays(90)),
      ),
      _GrantTimePreset(
        key: 'one-year',
        label: '1 年后',
        detail: zone.formatDateTime(utc(oneYear)),
        value: utc(oneYear),
      ),
    ];
  }

  bool _presetSelected(_GrantTimePreset preset) {
    final current = widget.initial;
    if (preset.clear) return current == null;
    if (current == null || preset.value == null) return false;
    return current.toUtc() == preset.value!.toUtc();
  }

  Future<void> _pickDate() async {
    final today = zone.toLocal(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _draftLocal,
      firstDate: DateTime(today.year - 1, today.month, today.day),
      lastDate: DateTime(today.year + 10, today.month, today.day),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _draftLocal = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _draftLocal.hour,
        _draftLocal.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_draftLocal),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _draftLocal = DateTime(
        _draftLocal.year,
        _draftLocal.month,
        _draftLocal.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final presets = _presets();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.from ? '设置生效时间' : '设置到期时间',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                '时区：${zone.name}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '常用选项',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in presets)
                    Tooltip(
                      message: preset.detail ?? preset.label,
                      child: ChoiceChip(
                        key: ValueKey('grant-time-preset-${preset.key}'),
                        label: Text(preset.label),
                        selected: _presetSelected(preset),
                        onSelected: (_) => Navigator.of(context).pop(
                          _GrantTimeChoice(preset.clear ? null : preset.value),
                        ),
                      ),
                    ),
                ],
              ),
              const Divider(height: 24),
              Text(
                '自定义时间',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('grant-time-date'),
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      label: Text(
                        '${_draftLocal.year}-${_two(_draftLocal.month)}-${_two(_draftLocal.day)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('grant-time-time'),
                      onPressed: _pickTime,
                      icon: const Icon(Icons.access_time_outlined, size: 18),
                      label: Text(
                        '${_two(_draftLocal.hour)}:${_two(_draftLocal.minute)}',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '将设置为 ${zone.formatDateTime(_toUtc(_draftLocal))}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('grant-time-confirm'),
                onPressed: () => Navigator.of(
                  context,
                ).pop(_GrantTimeChoice(_toUtc(_draftLocal))),
                child: const Text('确定'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
