import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/company/company_date.dart';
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
    final now = zone.toLocal(DateTime.now());
    final initial = zone.toLocal((from ? effective : expires) ?? now);
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final value = zone
        .at(
          CompanyDate(date.year, date.month, date.day),
          hour: time.hour,
          minute: time.minute,
        )
        .toUtc();
    setState(() {
      if (from) {
        effective = value;
      } else {
        expires = value;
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
      Widget stage(String title, Widget body, {VoidCallback? back}) =>
          PandoraPage(
            title: title,
            showBack: true,
            onBack: back,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (error != null)
                  ErrorView(
                    error: error!,
                    title: saveError ? '无法保存' : null,
                    onRetry: saveError ? grant : load,
                  ),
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

  Widget _employeeStep() => Column(
    children: [
      AssigneePicker(
        candidates: people,
        selected: selectedEmployees,
        showOrder: false,
        allowReorder: false,
        selectedLabel: '已选员工',
        onChanged: (people) => setState(() => selectedEmployees = people),
      ),
      FilledButton(
        onPressed: selectedEmployees.isEmpty
            ? null
            : () {
                setState(() => step = 2);
                unawaited(loadCustomers(customerQuery));
              },
        child: const Text('下一步'),
      ),
    ],
  );

  Widget _customerStep() {
    return Column(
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
        ListTile(
          title: const Text('全公司客户'),
          onTap: () => setState(() {
            customer = null;
            step = 3;
          }),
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

  Widget _optionsStep() {
    final zone = ref.watch(companyTimeZoneProvider);
    final categories = <String>[
      'profile',
      'contact',
      'source',
      'customer_task',
      'follow_up',
    ];
    if (!categories.contains(category)) category = 'profile';
    Widget heading(String label) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(label, style: Theme.of(context).textTheme.titleMedium),
    );
    Widget timeRow(bool start) {
      final value = start ? effective : expires;
      final fallback = start ? '立即生效' : '长期有效';
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(start ? '生效时间' : '到期时间'),
                Text(value == null ? fallback : zone.formatDateTime(value)),
              ],
            ),
          ),
          if (value != null)
            IconButton(
              tooltip: fallback,
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() {
                if (start) {
                  effective = null;
                } else {
                  expires = null;
                }
              }),
            ),
          TextButton(
            onPressed: () => pickDateTime(start),
            child: const Text('选择'),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('授权对象'),
        Text('客户：${customer == null ? '全公司客户' : crmText(customer!['name'])}'),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('员工（${selectedEmployees.length} 人）'),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final person in selectedEmployees)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  [
                    person.displayName,
                    person.positionPath,
                  ].where((value) => value.isNotEmpty).join(' · '),
                ),
              ),
          ],
        ),
        heading('授权范围'),
        DropdownButtonFormField<String>(
          isExpanded: true,
          itemHeight: null,
          initialValue: category,
          decoration: const InputDecoration(labelText: '授权项'),
          items: [
            for (final item in categories)
              DropdownMenuItem(
                value: item,
                child: Text(crmGrantCategoryLabels[item] ?? item),
              ),
          ],
          onChanged: (value) => setState(() {
            category = value ?? 'profile';
            sourceKey = null;
            fieldKey = null;
            selectedActions
              ..clear()
              ..add('read');
          }),
        ),
        const SizedBox(height: 18),
        if (category == 'source')
          DropdownButtonFormField<String>(
            isExpanded: true,
            itemHeight: null,
            initialValue: sourceKey,
            decoration: const InputDecoration(labelText: '信息来源'),
            items: [
              for (final source in sources)
                DropdownMenuItem(
                  value: crmText(source['key']),
                  child: Text(crmText(source['name'])),
                ),
            ],
            onChanged: (value) => setState(() {
              sourceKey = value;
              fieldKey = null;
            }),
          ),
        if (category == 'source') const SizedBox(height: 18),
        if (category == 'profile' ||
            category == 'contact' ||
            category == 'source')
          DropdownButtonFormField<String>(
            isExpanded: true,
            itemHeight: null,
            key: ValueKey((category, sourceKey)),
            initialValue: fieldKey ?? '',
            decoration: const InputDecoration(labelText: '字段'),
            items: [
              const DropdownMenuItem(value: '', child: Text('全部字段')),
              for (final field in fields)
                DropdownMenuItem(
                  value: crmText(field['key']),
                  child: Text(
                    crmText(field['label']).isEmpty
                        ? '资料字段'
                        : crmText(field['label']),
                  ),
                ),
            ],
            onChanged: (value) => setState(
              () => fieldKey = value == null || value.isEmpty ? null : value,
            ),
          ),
        heading('操作权限'),
        for (final action in availableActions)
          CheckboxListTile(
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
        if (needsName)
          CheckboxListTile(
            value: includeName,
            title: const Text('同时授予客户名称查看权'),
            subtitle: Text(
              includeName
                  ? '随本次授权一起提交'
                  : (selectedEmployees.every(_nameCoveredByExisting)
                        ? '已有名称授权可覆盖本次范围和期限'
                        : '本次客户范围和期限需要同时授予客户名称查看权'),
            ),
            onChanged: (value) => setState(() => includeName = value ?? false),
          ),
        heading('有效期限'),
        Text('公司时区 · ${zone.name}'),
        const SizedBox(height: 12),
        timeRow(true),
        const Divider(),
        timeRow(false),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        FilledButton(
          onPressed: busy || selectedActions.isEmpty ? null : grant,
          child: const Text('保存授权'),
        ),
      ],
    );
  }
}
