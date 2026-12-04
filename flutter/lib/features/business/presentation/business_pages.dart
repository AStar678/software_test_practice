import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/company/company_date.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../people/domain/person_summary.dart';
import '../../tasks/presentation/assignee_picker.dart';
import '../domain/business_permissions.dart';
import 'business_providers.dart';

const _businessTypes = <String, String>{
  'order': '订单',
  'annual_pass': '年卡',
  'service': '会员服务',
  'visit': '企业参访',
  'salon': '沙龙',
  'other': '其他',
};

const _recordStatuses = <String, String>{
  'pending': '待开展',
  'happened': '已发生',
  'cancelled': '已取消',
};

const _permissionLabels = <String, String>{
  BusinessPermissions.customerRead: '客户读取',
  BusinessPermissions.customerWrite: '客户维护',
  BusinessPermissions.businessWrite: '业务维护',
  BusinessPermissions.employeeStats: '员工统计',
};

String _text(Object? value) => value == null ? '' : value.toString();

int _number(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse(_text(value)) ?? fallback;
}

List<Map<String, Object?>> _maps(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map) Map<String, Object?>.from(item),
  ];
}

String _kindLabel(String kind) => kind == 'company' ? '企业客户' : '个人客户';

String _statusLabel(String status) => _recordStatuses[status] ?? status;

class BusinessWorkspacePage extends ConsumerStatefulWidget {
  const BusinessWorkspacePage({super.key, this.initialView});

  final String? initialView;

  @override
  ConsumerState<BusinessWorkspacePage> createState() =>
      _BusinessWorkspacePageState();
}

class _BusinessWorkspacePageState extends ConsumerState<BusinessWorkspacePage> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final permissions = ref.watch(businessPermissionsProvider);
    return permissions.when(
      loading: () => const PandoraPage(
        title: '客户与业务',
        showBack: true,
        child: LoadingView(label: '正在读取业务权限'),
      ),
      error: (error, _) => PandoraPage(
        title: '客户与业务',
        showBack: true,
        child: ErrorView(
          error: error,
          onRetry: () => ref.invalidate(businessPermissionsProvider),
        ),
      ),
      data: (value) {
        final views = <({String id, String label})>[
          if (value.canReadCustomers || value.canWriteBusiness)
            (id: 'customers', label: '客户'),
          if (value.canReadBusiness) (id: 'records', label: '业务记录'),
          if (value.canViewStats) (id: 'stats', label: '员工统计'),
          if (value.canManageGrants) (id: 'grants', label: '业务授权'),
        ];
        if (!value.entryVisible || views.isEmpty) {
          return const PandoraPage(
            title: '客户与业务',
            showBack: true,
            child: EmptyView(message: '当前账号没有客户与业务模块权限。'),
          );
        }
        final requested = widget.initialView;
        if (requested != null && !views.any((view) => view.id == requested)) {
          return const PandoraPage(
            title: '客户与业务',
            showBack: true,
            child: EmptyView(message: '当前账号无权访问该业务视图。'),
          );
        }
        final selected =
            _selected ??
            (requested != null && views.any((view) => view.id == requested)
                ? requested
                : views.first.id);
        final index = views.indexWhere((view) => view.id == selected);
        final current = views[index < 0 ? 0 : index];
        final body = switch (current.id) {
          'customers' => _CustomersView(permissions: value),
          'records' => _RecordsView(permissions: value),
          'stats' => const _StatsView(),
          _ => _GrantsView(permissions: value),
        };
        return PandoraPage(
          title: '客户与业务',
          showBack: true,
          actions: [
            IconButton(
              tooltip: '刷新权限',
              onPressed: () {
                ref.invalidate(businessPermissionsProvider);
                setState(() => _selected = null);
              },
              icon: const Icon(Icons.refresh),
            ),
          ],
          footer: views.length > 1
              ? NavigationBar(
                  selectedIndex: index < 0 ? 0 : index,
                  onDestinationSelected: (next) =>
                      setState(() => _selected = views[next].id),
                  destinations: [
                    for (final view in views)
                      NavigationDestination(
                        icon: Icon(switch (view.id) {
                          'customers' => Icons.storefront_outlined,
                          'records' => Icons.handshake_outlined,
                          'stats' => Icons.insights_outlined,
                          _ => Icons.admin_panel_settings_outlined,
                        }),
                        label: view.label,
                      ),
                  ],
                )
              : null,
          child: body,
        );
      },
    );
  }
}

class _CustomersView extends ConsumerStatefulWidget {
  const _CustomersView({required this.permissions});

  final BusinessPermissions permissions;

  @override
  ConsumerState<_CustomersView> createState() => _CustomersViewState();
}

class _CustomersViewState extends ConsumerState<_CustomersView> {
  final _search = TextEditingController();
  String? _kind;
  List<Map<String, Object?>> _items = const [];
  int _total = 0;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref
          .read(businessApiProvider)
          .customers(
            query: _search.text.trim().isEmpty ? null : _search.text.trim(),
            kind: _kind,
            limit: 100,
          );
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _items = _maps(data['items']);
        _total = _number(data['total']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => const _CustomerDialog(),
    );
    if (result == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final scope = 'business-customer:new';
    final key = keys.keyFor(
      scope: scope,
      method: 'POST',
      path: '/business/customers',
      body: result,
    );
    try {
      final created = await ref
          .read(businessApiProvider)
          .createCustomer(result, key);
      keys.complete(scope);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      await context.push('/business/customers/${_text(created['id'])}');
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate =
        widget.permissions.founder ||
        widget.permissions
                .grant(BusinessPermissions.customerWrite)
                ?.allCustomers ==
            true;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: '搜索客户名称、电话或邮箱',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String?>(
                value: _kind,
                hint: const Text('类型'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('全部')),
                  DropdownMenuItem(value: 'personal', child: Text('个人')),
                  DropdownMenuItem(value: 'company', child: Text('企业')),
                ],
                onChanged: (value) {
                  setState(() => _kind = value);
                  unawaited(_load());
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(
                '共 $_total 位',
                style: const TextStyle(color: PandoraColors.muted),
              ),
              const Spacer(),
              if (widget.permissions.canWriteBusiness)
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final changed = await context.push<bool>(
                      '/business/records/new',
                    );
                    if (changed == true && mounted) unawaited(_load());
                  },
                  icon: const Icon(Icons.add_business_outlined),
                  label: const Text('新建业务'),
                ),
              if (canCreate)
                FilledButton.tonalIcon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('新建客户'),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const LoadingView(label: '正在读取客户')
              : _error != null
              ? ErrorView(error: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 100),
                            EmptyView(message: '暂无符合条件的客户'),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            return ListTile(
                              title: Text(_text(item['name'])),
                              subtitle: Text(
                                [
                                  _kindLabel(_text(item['kind'])),
                                  if (_text(item['phone']).isNotEmpty)
                                    _text(item['phone']),
                                  if (!(item['profileReadable'] == true))
                                    '仅可查看业务摘要',
                                ].join(' · '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                await context.push(
                                  '/business/customers/${_text(item['id'])}',
                                );
                                if (mounted) unawaited(_load());
                              },
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }
}

class BusinessCustomerPage extends ConsumerStatefulWidget {
  const BusinessCustomerPage({super.key, required this.customerId});

  final String customerId;

  @override
  ConsumerState<BusinessCustomerPage> createState() =>
      _BusinessCustomerPageState();
}

class _BusinessCustomerPageState extends ConsumerState<BusinessCustomerPage> {
  Map<String, Object?>? _customer;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref
          .read(businessApiProvider)
          .customer(widget.customerId);
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _customer = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _edit() async {
    final customer = _customer;
    if (customer == null) return;
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _CustomerDialog(customer: customer),
    );
    if (result == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final id = _text(customer['id']);
    final scope = 'business-customer:$id';
    final key = keys.keyFor(
      scope: scope,
      method: 'PATCH',
      path: '/business/customers/$id',
      body: result,
      ifMatch: '"${_number(customer['rowVersion'])}"',
    );
    try {
      await ref
          .read(businessApiProvider)
          .updateCustomer(id, result, _number(customer['rowVersion']), key);
      keys.complete(scope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
      await _load();
    }
  }

  Future<void> _addContact([Map<String, Object?>? contact]) async {
    final customer = _customer;
    if (customer == null) return;
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _ContactDialog(contact: contact),
    );
    if (result == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final customerId = _text(customer['id']);
    final contactId = contact == null ? null : _text(contact['id']);
    final path = contactId == null
        ? '/business/customers/$customerId/contacts'
        : '/business/customers/$customerId/contacts/$contactId';
    final scope = 'business-contact:${contactId ?? 'new'}';
    final key = keys.keyFor(
      scope: scope,
      method: contactId == null ? 'POST' : 'PATCH',
      path: path,
      body: result,
      ifMatch: contactId == null
          ? null
          : '"${_number(contact?['rowVersion'])}"',
    );
    try {
      final api = ref.read(businessApiProvider);
      if (contactId == null) {
        await api.createContact(customerId, result, key);
      } else {
        await api.updateContact(
          customerId,
          contactId,
          result,
          _number(contact?['rowVersion']),
          key,
        );
      }
      keys.complete(scope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
    }
  }

  Future<void> _deleteContact(Map<String, Object?> contact) async {
    final customer = _customer;
    if (customer == null) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除联系人？'),
        content: Text('删除 ${_text(contact['name'])} 的联系人记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final scope = 'business-contact-delete:${_text(contact['id'])}';
    final key = keys.keyFor(
      scope: scope,
      method: 'DELETE',
      path:
          '/business/customers/${_text(customer['id'])}/contacts/${_text(contact['id'])}',
      body: const {},
    );
    try {
      await ref
          .read(businessApiProvider)
          .deleteContact(_text(customer['id']), _text(contact['id']), key);
      keys.complete(scope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
    }
  }

  Future<void> _addMembership() async {
    final customer = _customer;
    if (customer == null) return;
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => const _MembershipDialog(),
    );
    if (result == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final customerId = _text(customer['id']);
    final scope = 'business-membership:new';
    final key = keys.keyFor(
      scope: scope,
      method: 'POST',
      path: '/business/customers/$customerId/memberships',
      body: result,
    );
    try {
      await ref
          .read(businessApiProvider)
          .createMembership(customerId, result, key);
      keys.complete(scope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
    }
  }

  Future<void> _addBenefit(Map<String, Object?> membership) async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => const _BenefitDialog(),
    );
    if (result == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final scope = 'business-benefit:new:${_text(membership['id'])}';
    final key = keys.keyFor(
      scope: scope,
      method: 'POST',
      path: '/business/memberships/${_text(membership['id'])}/benefits',
      body: result,
    );
    try {
      await ref
          .read(businessApiProvider)
          .addBenefit(_text(membership['id']), result, key);
      keys.complete(scope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
    }
  }

  Future<void> _fulfill(Map<String, Object?> benefit) async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _FulfillDialog(benefit: benefit),
    );
    if (result == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final scope = 'business-fulfil:${_text(benefit['id'])}';
    final key = keys.keyFor(
      scope: scope,
      method: 'POST',
      path: '/business/benefits/${_text(benefit['id'])}/fulfillments',
      body: result,
    );
    try {
      await ref
          .read(businessApiProvider)
          .fulfill(_text(benefit['id']), result, key);
      keys.complete(scope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final permissions = ref.watch(businessPermissionsProvider).asData?.value;
    final canWrite = permissions?.canWriteCustomers == true;
    final businessGrant = permissions?.grant(BusinessPermissions.businessWrite);
    final canAddBusiness =
        permissions?.founder == true ||
        (businessGrant?.granted == true &&
            (businessGrant!.allCustomers ||
                businessGrant.customerIds.contains(widget.customerId)));
    return PandoraPage(
      title: '客户详情',
      showBack: true,
      actions: [
        if (canAddBusiness && _customer != null)
          IconButton(
            tooltip: '新建业务',
            onPressed: () async {
              final changed = await context.push<bool>(
                '/business/records/new?customerId=${Uri.encodeComponent(widget.customerId)}',
              );
              if (changed == true && mounted) await _load();
            },
            icon: const Icon(Icons.add_business_outlined),
          ),
        if (canWrite && _customer != null)
          IconButton(
            tooltip: '编辑客户',
            onPressed: _edit,
            icon: const Icon(Icons.edit_outlined),
          ),
        IconButton(
          tooltip: '刷新',
          onPressed: _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: _loading
          ? const LoadingView(label: '正在读取客户')
          : _error != null
          ? ErrorView(error: _error!, onRetry: _load)
          : _customer == null
          ? const EmptyView(message: '客户不存在')
          : _buildDetail(_customer!, canWrite),
    );
  }

  Widget _buildDetail(Map<String, Object?> customer, bool canWrite) {
    final contacts = _maps(customer['contacts']);
    final memberships = _maps(customer['memberships']);
    final records = _maps(customer['businessRecords']);
    final readProfile = customer['profileReadable'] == true;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _text(customer['name']),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _kindLabel(_text(customer['kind'])),
                    style: const TextStyle(color: PandoraColors.muted),
                  ),
                  if (readProfile) ...[
                    const SizedBox(height: 10),
                    _detailRow('联系电话', _text(customer['phone'])),
                    _detailRow('联系邮箱', _text(customer['email'])),
                    _detailRow('服务需求', _text(customer['serviceNeed'])),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text(
                        '当前授权只提供客户摘要，不展示联系方式、会员或履约资料。',
                        style: TextStyle(color: PandoraColors.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (readProfile) ...[
            if (_text(customer['kind']) == 'company') ...[
              _sectionHeader('联系人', canWrite ? () => _addContact() : null),
              if (contacts.isEmpty)
                const _Muted('暂无联系人')
              else
                for (final contact in contacts)
                  Card(
                    child: ListTile(
                      title: Text(_text(contact['name'])),
                      subtitle: Text(
                        [
                          if (_text(contact['title']).isNotEmpty)
                            _text(contact['title']),
                          if (_text(contact['phone']).isNotEmpty)
                            _text(contact['phone']),
                          if (_text(contact['email']).isNotEmpty)
                            _text(contact['email']),
                        ].join(' · '),
                      ),
                      trailing: canWrite
                          ? Wrap(
                              children: [
                                IconButton(
                                  tooltip: '编辑联系人',
                                  onPressed: () => _addContact(contact),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: '删除联系人',
                                  onPressed: () => _deleteContact(contact),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            )
                          : null,
                    ),
                  ),
            ],
            _sectionHeader('会员与权益', canWrite ? _addMembership : null),
            if (memberships.isEmpty)
              const _Muted('暂无会员资格')
            else
              for (final membership in memberships)
                _MembershipCard(
                  membership: membership,
                  canWrite: canWrite,
                  onAddBenefit: () => _addBenefit(membership),
                  onFulfill: _fulfill,
                ),
            _sectionHeader('业务历史', null),
            if (records.isEmpty)
              const _Muted('暂无可见业务记录')
            else
              for (final record in records)
                Card(
                  child: ListTile(
                    title: Text(_text(record['title'])),
                    subtitle: Text(
                      [
                        _businessTypes[_text(record['businessType'])] ??
                            _text(record['businessType']),
                        _text(record['businessDate']),
                        _statusLabel(_text(record['status'])),
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(
                      '/business/records/${_text(record['id'])}',
                    ),
                  ),
                ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, VoidCallback? action) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        if (action != null)
          TextButton.icon(
            onPressed: action,
            icon: const Icon(Icons.add),
            label: const Text('新增'),
          ),
      ],
    ),
  );

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: const TextStyle(color: PandoraColors.muted),
          ),
        ),
        Expanded(child: Text(value.isEmpty ? '未填写' : value)),
      ],
    ),
  );
}

class _MembershipCard extends StatelessWidget {
  const _MembershipCard({
    required this.membership,
    required this.canWrite,
    required this.onAddBenefit,
    required this.onFulfill,
  });

  final Map<String, Object?> membership;
  final bool canWrite;
  final VoidCallback onAddBenefit;
  final ValueChanged<Map<String, Object?>> onFulfill;

  @override
  Widget build(BuildContext context) {
    final status = _text(membership['status']);
    final statusText = switch (status) {
      'active' => '生效中',
      'expired' => '已到期',
      _ => '尚未生效',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _text(membership['membershipType']),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text(statusText)),
                if (canWrite)
                  IconButton(
                    tooltip: '新增权益',
                    onPressed: onAddBenefit,
                    icon: const Icon(Icons.add_card_outlined),
                  ),
              ],
            ),
            Text(
              '有效期 ${_text(membership['startDate'])} 至 ${_text(membership['endDate'])}',
              style: const TextStyle(color: PandoraColors.muted),
            ),
            const SizedBox(height: 8),
            for (final benefit in _maps(membership['benefits']))
              _BenefitRow(
                benefit: benefit,
                canWrite: canWrite,
                onFulfill: () => onFulfill(benefit),
              ),
          ],
        ),
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({
    required this.benefit,
    required this.canWrite,
    required this.onFulfill,
  });

  final Map<String, Object?> benefit;
  final bool canWrite;
  final VoidCallback onFulfill;

  @override
  Widget build(BuildContext context) {
    final quota = _text(benefit['fulfillmentMode']) == 'quota';
    final completed = _text(benefit['completedOn']).isNotEmpty;
    final history = _maps(benefit['fulfillments']);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F8F7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(_text(benefit['name']))),
              Text(
                quota
                    ? '剩余 ${_number(benefit['remaining'])} / ${_number(benefit['quotaTotal'])} 次'
                    : (completed ? '已完成' : '未完成'),
                style: TextStyle(
                  color: completed && !quota
                      ? PandoraColors.completed
                      : PandoraColors.muted,
                ),
              ),
            ],
          ),
          if (history.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '最近履约：${_text(history.first['occurredOn'])} '
                '${_text(history.first['action']) == 'complete' ? '完成' : '使用 ${_number(history.first['amount'])} 次'}',
                style: const TextStyle(
                  color: PandoraColors.muted,
                  fontSize: 12,
                ),
              ),
            ),
          if (canWrite)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onFulfill,
                child: Text(quota ? '登记使用' : (completed ? '已履约' : '登记完成')),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecordsView extends ConsumerStatefulWidget {
  const _RecordsView({required this.permissions});

  final BusinessPermissions permissions;

  @override
  ConsumerState<_RecordsView> createState() => _RecordsViewState();
}

class _RecordsViewState extends ConsumerState<_RecordsView> {
  List<Map<String, Object?>> _items = const [];
  int _total = 0;
  String? _type;
  String? _status;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref
          .read(businessApiProvider)
          .records(type: _type, status: _status, limit: 100);
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _items = _maps(data['items']);
        _total = _number(data['total']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    final changed = await context.push<bool>('/business/records/new');
    if (changed == true && mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              DropdownButton<String?>(
                value: _type,
                hint: const Text('业务类型'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('全部类型')),
                  for (final entry in _businessTypes.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) {
                  setState(() => _type = value);
                  unawaited(_load());
                },
              ),
              const SizedBox(width: 12),
              DropdownButton<String?>(
                value: _status,
                hint: const Text('状态'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('全部状态')),
                  DropdownMenuItem(value: 'pending', child: Text('待开展')),
                  DropdownMenuItem(value: 'happened', child: Text('已发生')),
                  DropdownMenuItem(value: 'cancelled', child: Text('已取消')),
                ],
                onChanged: (value) {
                  setState(() => _status = value);
                  unawaited(_load());
                },
              ),
              const Spacer(),
              Text(
                '共 $_total 条',
                style: const TextStyle(color: PandoraColors.muted),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              if (widget.permissions.canWriteBusiness)
                FilledButton.tonalIcon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('新建业务'),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const LoadingView(label: '正在读取业务记录')
              : _error != null
              ? ErrorView(error: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 100),
                            EmptyView(message: '暂无符合条件的业务记录'),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            return ListTile(
                              title: Text(_text(item['title'])),
                              subtitle: Text(
                                [
                                  _businessTypes[_text(item['businessType'])] ??
                                      _text(item['businessType']),
                                  _text(item['businessDate']),
                                  _statusLabel(_text(item['status'])),
                                  '主责 ${_text(item['ownerName'])}',
                                ].join(' · '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                await context.push(
                                  '/business/records/${_text(item['id'])}',
                                );
                                if (mounted) unawaited(_load());
                              },
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }
}

class BusinessRecordPage extends ConsumerStatefulWidget {
  const BusinessRecordPage({super.key, required this.recordId});

  final String recordId;

  @override
  ConsumerState<BusinessRecordPage> createState() => _BusinessRecordPageState();
}

class _BusinessRecordPageState extends ConsumerState<BusinessRecordPage> {
  Map<String, Object?>? _record;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(businessApiProvider).record(widget.recordId);
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _record = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _edit() async {
    final changed = await context.push<bool>(
      '/business/records/${widget.recordId}/edit',
    );
    if (changed == true && mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final permissions = ref.watch(businessPermissionsProvider).asData?.value;
    final record = _record;
    final limited = _text(record?['view']) == 'summary';
    final canEdit =
        !limited &&
        permissions?.canWriteBusiness == true &&
        _text(record?['status']) == 'pending';
    return PandoraPage(
      title: '业务详情',
      showBack: true,
      actions: [
        if (canEdit)
          IconButton(
            tooltip: '编辑业务',
            onPressed: _edit,
            icon: const Icon(Icons.edit_outlined),
          ),
        IconButton(
          tooltip: '刷新',
          onPressed: _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: _loading
          ? const LoadingView(label: '正在读取业务记录')
          : _error != null
          ? ErrorView(error: _error!, onRetry: _load)
          : record == null
          ? const EmptyView(message: '业务记录不存在')
          : limited
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  _text(record['summary']),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _detail(
                  '类型',
                  _businessTypes[_text(record['businessType'])] ??
                      _text(record['businessType']),
                ),
                _detail('发生日期', _text(record['businessDate'])),
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                    '统计授权下仅显示业务类型、发生日期和摘要，不提供客户或人员资料。',
                    style: TextStyle(color: PandoraColors.muted),
                  ),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  _text(record['title']),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _detail(
                  '类型',
                  _businessTypes[_text(record['businessType'])] ??
                      _text(record['businessType']),
                ),
                _detail('发生日期', _text(record['businessDate'])),
                _detail('状态', _statusLabel(_text(record['status']))),
                _detailLinks('主责', [
                  (
                    id: _text(record['ownerEmployeeId']),
                    name: _text(record['ownerName']),
                    person: true,
                  ),
                ]),
                _detailLinks('客户', [
                  for (final customer in _maps(record['customers']))
                    (
                      id: _text(customer['id']),
                      name: _text(customer['name']),
                      person: false,
                    ),
                ]),
                _detailLinks('参与人', [
                  for (final person in _maps(record['participants']))
                    (
                      id: _text(person['id']),
                      name: _text(person['displayName']),
                      person: true,
                    ),
                ]),
                if (_text(record['status']) == 'cancelled')
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      '已取消业务不计入员工贡献统计。',
                      style: TextStyle(color: PandoraColors.muted),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: PandoraColors.muted),
          ),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '未填写' : value,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      ],
    ),
  );

  Widget _detailLinks(
    String label,
    List<({String id, String name, bool person})> links,
  ) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: PandoraColors.muted),
          ),
        ),
        Expanded(
          child: links.isEmpty
              ? Text('未填写', style: Theme.of(context).textTheme.bodyLarge)
              : Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final link in links)
                      TextButton(
                        onPressed: link.id.isEmpty
                            ? null
                            : () async {
                                await context.push(
                                  link.person
                                      ? '/people/${Uri.encodeComponent(link.id)}?from=business'
                                      : '/business/customers/${Uri.encodeComponent(link.id)}',
                                );
                                if (mounted) unawaited(_load());
                              },
                        child: Text(link.name),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}

class BusinessRecordFormPage extends ConsumerStatefulWidget {
  const BusinessRecordFormPage({
    super.key,
    this.recordId,
    this.initialCustomerId,
  });

  final String? recordId;
  final String? initialCustomerId;

  @override
  ConsumerState<BusinessRecordFormPage> createState() =>
      _BusinessRecordFormPageState();
}

class _BusinessRecordFormPageState
    extends ConsumerState<BusinessRecordFormPage> {
  final _title = TextEditingController();
  final _date = TextEditingController();
  String _type = 'service';
  String _status = 'pending';
  String? _ownerId;
  final Set<String> _customerIds = {};
  final Set<String> _participantIds = {};
  List<Map<String, Object?>> _customers = const [];
  List<Map<String, Object?>> _people = const [];
  Map<String, Object?>? _existing;
  Object? _error;
  bool _loading = true;
  bool _saving = false;

  bool get _editing => widget.recordId != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialCustomerId != null) {
      _customerIds.add(widget.initialCustomerId!);
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _title.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(businessApiProvider);
      final customers = await api.customers(limit: 100);
      final people = await api.candidates();
      Map<String, Object?>? record;
      if (_editing) record = await api.record(widget.recordId!);
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _customers = _maps(customers['items']);
        _people = _maps(people['items']);
        _existing = record;
        if (record != null) {
          _title.text = _text(record['title']);
          _type = _text(record['businessType']);
          _status = _text(record['status']);
          _date.text = _text(record['businessDate']);
          _ownerId = _text(record['ownerEmployeeId']);
          _customerIds
            ..clear()
            ..addAll(_maps(record['customers']).map((row) => _text(row['id'])));
          _participantIds
            ..clear()
            ..addAll(
              _maps(record['participants']).map((row) => _text(row['id'])),
            );
        } else {
          _date.text = CompanyDate.fromDateTime(DateTime.now()).iso;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final initial =
        CompanyDate.tryParse(_date.text) ??
        CompanyDate.fromDateTime(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2040, 12, 31),
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() {
        _date.text = CompanyDate.fromDateTime(picked).iso;
      });
    }
  }

  Future<void> _pickCustomers() async {
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _BusinessPickerDialog(
        title: '选择客户',
        items: _customers,
        selected: _customerIds,
        customerSearch: (query) async => _maps(
          (await ref
              .read(businessApiProvider)
              .customers(
                query: query.isEmpty ? null : query,
                limit: 100,
              ))['items'],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _customerIds
          ..clear()
          ..addAll(picked);
      });
    }
  }

  PersonSummary _personSummary(String id) {
    final known = _people.where((person) => _text(person['id']) == id).firstOrNull;
    if (known != null) return PersonSummary.fromJson(known);
    if (id == _ownerId) {
      final name = _text(_existing?['ownerName']);
      return PersonSummary(
        id: id,
        displayName: name.isEmpty ? '当前主责' : name,
      );
    }
    final participant = _maps(_existing?['participants'])
        .where((person) => _text(person['id']) == id)
        .firstOrNull;
    return PersonSummary(
      id: id,
      displayName: participant == null ? '已选员工' : _text(participant['displayName']),
    );
  }

  Future<void> _pickPeople({required bool owner}) async {
    final candidates = <PersonSummary>[
      for (final person in _people)
        if (owner || _text(person['id']) != _ownerId)
          PersonSummary.fromJson(person),
    ];
    final selected = owner
        ? <PersonSummary>[if (_ownerId != null) _personSummary(_ownerId!)]
        : <PersonSummary>[
            for (final id in _participantIds) _personSummary(id),
          ];
    final picked = await showDialog<List<PersonSummary>>(
      context: context,
      builder: (_) => _PersonPickerDialog(
        title: owner ? '选择主责员工' : '选择参与员工',
        candidates: candidates,
        selected: selected,
        single: owner,
        selectedLabel: owner ? '已选主责' : '已选参与员工',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (owner) {
        _ownerId = picked.isEmpty ? null : picked.first.id;
        _participantIds.remove(_ownerId);
      } else {
        _participantIds
          ..clear()
          ..addAll(picked.map((person) => person.id));
      }
    });
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final date = _date.text.trim();
    if (title.isEmpty || _customerIds.isEmpty || _ownerId == null) {
      setState(() => _error = StateError('请填写业务名称、关联客户和主责员工'));
      return;
    }
    if (_participantIds.contains(_ownerId)) {
      setState(() => _error = StateError('主责不能重复列入参与人'));
      return;
    }
    final body = <String, Object?>{
      'title': title,
      'businessType': _type,
      'businessDate': date,
      'status': _status,
      'customerIds': _customerIds.toList(),
      'ownerEmployeeId': _ownerId,
      'participantIds': _participantIds.toList(),
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    final keys = ref.read(operationKeysProvider);
    final id = _existing == null ? null : _text(_existing!['id']);
    final scope = 'business-record:${id ?? 'new'}';
    final path = id == null
        ? '/business/business-records'
        : '/business/business-records/$id';
    final key = keys.keyFor(
      scope: scope,
      method: id == null ? 'POST' : 'PATCH',
      path: path,
      body: body,
      ifMatch: id == null ? null : '"${_number(_existing!['rowVersion'])}"',
    );
    try {
      final api = ref.read(businessApiProvider);
      if (id == null) {
        await api.createRecord(body, key);
      } else {
        await api.updateRecord(
          id,
          body,
          _number(_existing!['rowVersion']),
          key,
        );
      }
      keys.complete(scope);
      if (!mounted) return;
      context.pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final permissions = ref.watch(businessPermissionsProvider).asData?.value;
    if (permissions?.canWriteBusiness != true) {
      return const PandoraPage(
        title: '业务记录',
        showBack: true,
        child: EmptyView(message: '当前账号无权维护业务记录。'),
      );
    }
    return PandoraPage(
      title: _editing ? '编辑业务' : '新建业务',
      showBack: true,
      actions: [
        TextButton(
          onPressed: _loading || _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存'),
        ),
      ],
      child: _loading
          ? const LoadingView(label: '正在读取可选内容')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _title,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: '业务名称'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: '业务类型'),
                  items: [
                    for (final entry in _businessTypes.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: (value) => setState(() => _type = value ?? _type),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _date,
                  readOnly: true,
                  onTap: _pickDate,
                  decoration: const InputDecoration(
                    labelText: '业务发生日期',
                    suffixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: const InputDecoration(labelText: '状态'),
                  items: const [
                    DropdownMenuItem(value: 'pending', child: Text('待开展')),
                    DropdownMenuItem(value: 'happened', child: Text('已发生')),
                  ],
                  onChanged: (value) =>
                      setState(() => _status = value ?? _status),
                ),
                const SizedBox(height: 16),
                ListTile(
                  title: const Text('关联客户'),
                  subtitle: Text('已选 ${_customerIds.length} 位'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _pickCustomers,
                ),
                const SizedBox(height: 16),
                ListTile(
                  title: const Text('主责员工'),
                  subtitle: Text(
                    _people
                            .where((p) => _text(p['id']) == _ownerId)
                            .map((p) => _text(p['displayName']))
                            .firstOrNull ??
                        '请选择',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pickPeople(owner: true),
                ),
                const SizedBox(height: 16),
                ListTile(
                  title: const Text('参与员工'),
                  subtitle: Text('已选 ${_participantIds.length} 位'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pickPeople(owner: false),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      userMessageFor(_error!),
                      style: const TextStyle(color: PandoraColors.overdue),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _StatsView extends ConsumerStatefulWidget {
  const _StatsView();

  @override
  ConsumerState<_StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends ConsumerState<_StatsView> {
  List<Map<String, Object?>> _people = const [];
  String? _employeeId;
  late final TextEditingController _from;
  late final TextEditingController _to;
  Map<String, Object?>? _result;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final today = ref.read(businessDateProvider);
    _from = TextEditingController(text: today.firstDayOfMonth.iso);
    _to = TextEditingController(text: today.iso);
    unawaited(_loadPeople());
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _loadPeople() async {
    final epoch = ref.read(accountEpochProvider);
    try {
      final data = await ref
          .read(businessApiProvider)
          .candidates(includeInactive: true);
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _people = _maps(data['items']);
        _employeeId ??= _people.isEmpty ? null : _text(_people.first['id']);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _people = const [];
        _employeeId = null;
        _result = null;
        _error = error;
        _loading = false;
      });
      if (error is ApiException && error.isForbidden) {
        ref.invalidate(businessPermissionsProvider);
      }
    }
  }

  Future<void> _pick(TextEditingController controller) async {
    final initial =
        CompanyDate.tryParse(controller.text) ??
        CompanyDate.fromDateTime(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2040, 12, 31),
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() => controller.text = CompanyDate.fromDateTime(picked).iso);
    }
  }

  Future<void> _query() async {
    if (_employeeId == null) return;
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _error = null;
      _loading = true;
      _result = null;
    });
    try {
      final data = await ref
          .read(businessApiProvider)
          .stats(
            employeeId: _employeeId!,
            from: _from.text.trim(),
            to: _to.text.trim(),
            limit: 100,
          );
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _result = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _result = null;
        _error = error;
        _loading = false;
      });
      if (error is ApiException && error.isForbidden) {
        ref.invalidate(businessPermissionsProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _people.isEmpty) {
      return const LoadingView(label: '正在读取员工列表');
    }
    final result = _result;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          initialValue:
              _people.any((person) => _text(person['id']) == _employeeId)
              ? _employeeId
              : null,
          decoration: const InputDecoration(labelText: '员工（含历史离职）'),
          items: [
            for (final person in _people)
              DropdownMenuItem(
                value: _text(person['id']),
                child: Text(
                  '${_text(person['displayName'])}'
                  '${_text(person['departmentName']).isEmpty ? '' : ' · ${_text(person['departmentName'])}'}',
                ),
              ),
          ],
          onChanged: (value) => setState(() => _employeeId = value),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _from,
                readOnly: true,
                onTap: () => _pick(_from),
                decoration: const InputDecoration(labelText: '开始日期'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _to,
                readOnly: true,
                onTap: () => _pick(_to),
                decoration: const InputDecoration(labelText: '结束日期'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _employeeId == null ? null : _query,
              icon: const Icon(Icons.search),
              label: const Text('查询'),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              userMessageFor(_error!),
              style: const TextStyle(color: PandoraColors.overdue),
            ),
          ),
        if (result != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _count('主责', _number(result['ownerCount'])),
                  _count('参与', _number(result['participantCount'])),
                  _count('合计', _number(result['total'])),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_maps(result['items']).isEmpty)
            const EmptyView(message: '该日期范围内没有已发生的贡献记录')
          else
            for (final item in _maps(result['items']))
              ListTile(
                leading: Icon(
                  _text(item['contributionRole']) == 'owner'
                      ? Icons.person_pin_circle_outlined
                      : Icons.group_outlined,
                ),
                title: Text(_text(item['summary'])),
                subtitle: Text(
                  _text(item['contributionRole']) == 'owner' ? '主责' : '参与',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(
                  '/business/records/${Uri.encodeComponent(_text(item['businessId']))}',
                ),
              ),
        ],
      ],
    );
  }

  Widget _count(String label, int value) => Column(
    children: [
      Text('$value', style: Theme.of(context).textTheme.headlineSmall),
      Text(label, style: const TextStyle(color: PandoraColors.muted)),
    ],
  );
}

class _GrantsView extends ConsumerStatefulWidget {
  const _GrantsView({required this.permissions});

  final BusinessPermissions permissions;

  @override
  ConsumerState<_GrantsView> createState() => _GrantsViewState();
}

class _GrantsViewState extends ConsumerState<_GrantsView> {
  List<Map<String, Object?>> _items = const [];
  List<Map<String, Object?>> _employees = const [];
  List<Map<String, Object?>> _customers = const [];
  bool _loading = true;
  Object? _error;
  String? _selectedEmployeeId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final epoch = ref.read(accountEpochProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(businessApiProvider).grants();
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _items = _maps(data['items']);
        _employees = _maps(data['employees']);
        _customers = _maps(data['customers']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted || epoch != ref.read(accountEpochProvider)) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Map<String, Object?>? _grantFor(String employeeId, String permission) {
    for (final item in _items) {
      if (_text(item['employeeId']) == employeeId &&
          _text(item['permissionCode']) == permission) {
        return item;
      }
    }
    return null;
  }

  Future<void> _toggle(String employeeId, String permission) async {
    final current = _grantFor(employeeId, permission);
    if (current != null) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('撤销授权？'),
          content: Text('撤销 ${_permissionLabels[permission]} 权限后，旧会话也会立即失权。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('撤销'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final keys = ref.read(operationKeysProvider);
      final scope = 'business-grant:$employeeId:$permission';
      final key = keys.keyFor(
        scope: scope,
        method: 'DELETE',
        path: '/business/grants/$employeeId/$permission',
        body: const {},
      );
      try {
        await ref.read(businessApiProvider).revoke(employeeId, permission, key);
        keys.complete(scope);
        await _load();
      } catch (error) {
        if (!mounted) return;
        _showError(context, error);
      }
      return;
    }
    final scope = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) =>
          _GrantDialog(permission: permission, customers: _customers),
    );
    if (scope == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final keyScope = 'business-grant:$employeeId:$permission';
    final key = keys.keyFor(
      scope: keyScope,
      method: 'PUT',
      path: '/business/grants/$employeeId/$permission',
      body: scope,
    );
    try {
      await ref
          .read(businessApiProvider)
          .grant(employeeId, permission, scope, key);
      keys.complete(keyScope);
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: '正在读取业务授权');
    if (_error != null) return ErrorView(error: _error!, onRetry: _load);
    final selected = _employees
        .where((e) => _text(e['id']) == _selectedEmployeeId)
        .firstOrNull;
    final departments =
        _employees
            .map(
              (e) => _text(e['departmentName']).isEmpty
                  ? '公司'
                  : _text(e['departmentName']),
            )
            .toSet()
            .toList()
          ..sort();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (selected == null)
            for (final department in departments)
              ExpansionTile(
                title: Text(department),
                children: [
                  for (final team
                      in _employees
                          .where(
                            (e) =>
                                (_text(e['departmentName']).isEmpty
                                    ? '公司'
                                    : _text(e['departmentName'])) ==
                                department,
                          )
                          .map(
                            (e) => _text(e['teamName']).isEmpty
                                ? '部门直属'
                                : _text(e['teamName']),
                          )
                          .toSet())
                    ExpansionTile(
                      title: Text(team),
                      children: [
                        for (final employee in _employees.where(
                          (e) =>
                              (_text(e['departmentName']).isEmpty
                                      ? '公司'
                                      : _text(e['departmentName'])) ==
                                  department &&
                              (_text(e['teamName']).isEmpty
                                      ? '部门直属'
                                      : _text(e['teamName'])) ==
                                  team,
                        ))
                          ListTile(
                            title: Text(_text(employee['displayName'])),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => setState(
                              () => _selectedEmployeeId = _text(employee['id']),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
          if (selected != null) ...[
            TextButton.icon(
              onPressed: () => setState(() => _selectedEmployeeId = null),
              icon: const Icon(Icons.arrow_back),
              label: const Text('返回员工列表'),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text(selected['displayName']),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_text(selected['departmentName']).isNotEmpty)
                      Text(
                        _text(selected['departmentName']),
                        style: const TextStyle(color: PandoraColors.muted),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final permission in _permissionLabels.keys)
                          FilterChip(
                            label: Text(_permissionLabels[permission]!),
                            selected:
                                _grantFor(_text(selected['id']), permission) !=
                                null,
                            onSelected: (_) =>
                                _toggle(_text(selected['id']), permission),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GrantDialog extends StatefulWidget {
  const _GrantDialog({required this.permission, required this.customers});

  final String permission;
  final List<Map<String, Object?>> customers;

  @override
  State<_GrantDialog> createState() => _GrantDialogState();
}

class _GrantDialogState extends State<_GrantDialog> {
  late String _scope;
  final Set<String> _customerIds = {};

  @override
  void initState() {
    super.initState();
    _scope = widget.permission == BusinessPermissions.employeeStats
        ? 'all'
        : 'all';
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.permission == BusinessPermissions.employeeStats;
    return AlertDialog(
      title: Text('授予${_permissionLabels[widget.permission]}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!stats) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'all', label: Text('全部客户')),
                    ButtonSegment(value: 'selected', label: Text('指定客户')),
                  ],
                  selected: {_scope},
                  onSelectionChanged: (value) =>
                      setState(() => _scope = value.first),
                ),
                if (_scope == 'selected') ...[
                  const SizedBox(height: 12),
                  if (widget.customers.isEmpty)
                    const Text('暂无可选客户')
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final customer in widget.customers)
                          FilterChip(
                            label: Text(_text(customer['name'])),
                            selected: _customerIds.contains(
                              _text(customer['id']),
                            ),
                            onSelected: (selected) {
                              setState(() {
                                if (selected) {
                                  _customerIds.add(_text(customer['id']));
                                } else {
                                  _customerIds.remove(_text(customer['id']));
                                }
                              });
                            },
                          ),
                      ],
                    ),
                ],
              ] else
                const Text('统计权限只返回最小贡献摘要，不绑定客户范围。'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (!stats && _scope == 'selected' && _customerIds.isEmpty) return;
            Navigator.of(context).pop({
              'scopeType': stats ? 'all' : _scope,
              'customerIds': stats || _scope == 'all'
                  ? <String>[]
                  : _customerIds.toList(),
            });
          },
          child: const Text('保存授权'),
        ),
      ],
    );
  }
}

/// 业务选人弹窗复用任务表单的组织树、搜索和已选人员展示，确认后才回写表单。
class _PersonPickerDialog extends StatefulWidget {
  const _PersonPickerDialog({
    required this.title,
    required this.candidates,
    required this.selected,
    required this.single,
    required this.selectedLabel,
  });

  final String title;
  final List<PersonSummary> candidates;
  final List<PersonSummary> selected;
  final bool single;
  final String selectedLabel;

  @override
  State<_PersonPickerDialog> createState() => _PersonPickerDialogState();
}

class _PersonPickerDialogState extends State<_PersonPickerDialog> {
  late List<PersonSummary> _selected;

  @override
  void initState() {
    super.initState();
    _selected = List<PersonSummary>.from(widget.selected);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: 470,
        child: SingleChildScrollView(
          child: AssigneePicker(
            selected: _selected,
            candidates: widget.candidates,
            single: widget.single,
            allowReorder: false,
            showOrder: widget.single,
            selectedLabel: widget.selectedLabel,
            searchLabel: '搜索姓名、部门或团队',
            onChanged: (next) => setState(() => _selected = next),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _BusinessPickerDialog extends StatefulWidget {
  const _BusinessPickerDialog({
    required this.title,
    required this.items,
    required this.selected,
    this.customerSearch,
  });

  final String title;
  final List<Map<String, Object?>> items;
  final Set<String> selected;
  final Future<List<Map<String, Object?>>> Function(String)? customerSearch;

  @override
  State<_BusinessPickerDialog> createState() => _BusinessPickerDialogState();
}

class _BusinessPickerDialogState extends State<_BusinessPickerDialog> {
  final _search = TextEditingController();
  Timer? _timer;
  late Set<String> _selected;
  late List<Map<String, Object?>> _items;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _selected = {...widget.selected}..remove('');
    _items = widget.items;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    if (widget.customerSearch == null) {
      setState(() {});
      return;
    }
    setState(() => _loading = true);
    try {
      final items = await widget.customerSearch!(_search.text.trim());
      if (mounted) {
        setState(() {
          _items = items;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final shown = widget.customerSearch == null
        ? _items
              .where(
                (item) =>
                    '${_text(item['displayName'])} ${_text(item['departmentName'])} ${_text(item['teamName'])}'
                        .toLowerCase()
                        .contains(query),
              )
              .toList()
        : _items;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: 470,
        child: Column(
          children: [
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: '搜索',
              ),
              onChanged: (_) {
                _timer?.cancel();
                _timer = Timer(const Duration(milliseconds: 300), _lookup);
              },
            ),
            Row(
              children: [
                Text('已选 ${_selected.length} 位'),
                const Spacer(),
                TextButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () => setState(_selected.clear),
                  child: const Text('清空已选'),
                ),
              ],
            ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, index) {
                  final item = shown[index];
                  final id = _text(item['id']);
                  return CheckboxListTile(
                    title: Text(
                      _text(item['name']).isNotEmpty
                          ? _text(item['name'])
                          : _text(item['displayName']),
                    ),
                    subtitle: _text(item['departmentName']).isEmpty
                        ? null
                        : Text(_text(item['departmentName'])),
                    value: _selected.contains(id),
                    onChanged: (_) => setState(() {
                      if (_selected.contains(id)) {
                        _selected.remove(id);
                      } else {
                        _selected.add(id);
                      }
                    }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _CustomerDialog extends StatefulWidget {
  const _CustomerDialog({this.customer});

  final Map<String, Object?>? customer;

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _need;
  late String _kind;

  @override
  void initState() {
    super.initState();
    final customer = widget.customer;
    _name = TextEditingController(text: _text(customer?['name']));
    _phone = TextEditingController(text: _text(customer?['phone']));
    _email = TextEditingController(text: _text(customer?['email']));
    _need = TextEditingController(text: _text(customer?['serviceNeed']));
    _kind = _text(customer?['kind']).isEmpty
        ? 'company'
        : _text(customer?['kind']);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _need.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.customer != null;
    return AlertDialog(
      title: Text(editing ? '编辑客户' : '新建客户'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: '客户类型'),
                items: const [
                  DropdownMenuItem(value: 'personal', child: Text('个人客户')),
                  DropdownMenuItem(value: 'company', child: Text('企业客户')),
                ],
                onChanged: editing
                    ? null
                    : (value) => setState(() => _kind = value ?? _kind),
              ),
              TextField(
                controller: _name,
                maxLength: 200,
                decoration: const InputDecoration(labelText: '客户名称'),
              ),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(labelText: '联系电话'),
              ),
              TextField(
                controller: _email,
                decoration: const InputDecoration(labelText: '联系邮箱'),
              ),
              TextField(
                controller: _need,
                maxLines: 2,
                maxLength: 4000,
                decoration: const InputDecoration(labelText: '服务需求'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            Navigator.of(context).pop({
              if (!editing) 'kind': _kind,
              'name': name,
              'phone': _phone.text.trim(),
              'email': _email.text.trim(),
              'serviceNeed': _need.text.trim(),
            });
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({this.contact});

  final Map<String, Object?>? contact;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  late final TextEditingController _name;
  late final TextEditingController _title;
  late final TextEditingController _phone;
  late final TextEditingController _email;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: _text(widget.contact?['name']));
    _title = TextEditingController(text: _text(widget.contact?['title']));
    _phone = TextEditingController(text: _text(widget.contact?['phone']));
    _email = TextEditingController(text: _text(widget.contact?['email']));
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.contact == null ? '新增联系人' : '编辑联系人'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                maxLength: 100,
                decoration: const InputDecoration(labelText: '姓名'),
              ),
              TextField(
                controller: _title,
                maxLength: 100,
                decoration: const InputDecoration(labelText: '职务'),
              ),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(labelText: '电话'),
              ),
              TextField(
                controller: _email,
                decoration: const InputDecoration(labelText: '邮箱'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) return;
            Navigator.of(context).pop({
              'name': _name.text.trim(),
              'title': _title.text.trim(),
              'phone': _phone.text.trim(),
              'email': _email.text.trim(),
            });
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _MembershipDialog extends StatefulWidget {
  const _MembershipDialog();

  @override
  State<_MembershipDialog> createState() => _MembershipDialogState();
}

class _MembershipDialogState extends State<_MembershipDialog> {
  final _type = TextEditingController();
  final _start = TextEditingController(
    text: CompanyDate.fromDateTime(DateTime.now()).iso,
  );
  final _end = TextEditingController(
    text: CompanyDate.fromDateTime(DateTime.now()).addDays(365).iso,
  );

  @override
  void dispose() {
    _type.dispose();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  Future<void> _pick(TextEditingController controller) async {
    final initial =
        CompanyDate.tryParse(controller.text) ??
        CompanyDate.fromDateTime(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2040, 12, 31),
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() => controller.text = CompanyDate.fromDateTime(picked).iso);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新增会员资格'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _type,
              maxLength: 100,
              decoration: const InputDecoration(labelText: '会员类型'),
            ),
            TextField(
              controller: _start,
              readOnly: true,
              onTap: () => _pick(_start),
              decoration: const InputDecoration(labelText: '开始日期'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _end,
              readOnly: true,
              onTap: () => _pick(_end),
              decoration: const InputDecoration(labelText: '到期日期'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_type.text.trim().isEmpty) return;
            Navigator.of(context).pop({
              'membershipType': _type.text.trim(),
              'startDate': _start.text.trim(),
              'endDate': _end.text.trim(),
            });
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _BenefitDialog extends StatefulWidget {
  const _BenefitDialog();

  @override
  State<_BenefitDialog> createState() => _BenefitDialogState();
}

class _BenefitDialogState extends State<_BenefitDialog> {
  final _name = TextEditingController();
  final _quota = TextEditingController(text: '1');
  String _mode = 'quota';

  @override
  void dispose() {
    _name.dispose();
    _quota.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新增权益'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              maxLength: 120,
              decoration: const InputDecoration(labelText: '权益名称'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _mode,
              decoration: const InputDecoration(labelText: '履约方式'),
              items: const [
                DropdownMenuItem(value: 'quota', child: Text('按次数核销')),
                DropdownMenuItem(value: 'completion', child: Text('按完成状态')),
              ],
              onChanged: (value) => setState(() => _mode = value ?? _mode),
            ),
            if (_mode == 'quota')
              TextField(
                controller: _quota,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '总次数'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) return;
            final quota = int.tryParse(_quota.text.trim());
            if (_mode == 'quota' && (quota == null || quota <= 0)) return;
            Navigator.of(context).pop({
              'name': _name.text.trim(),
              'fulfillmentMode': _mode,
              if (_mode == 'quota') 'quotaTotal': quota,
            });
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _FulfillDialog extends StatefulWidget {
  const _FulfillDialog({required this.benefit});

  final Map<String, Object?> benefit;

  @override
  State<_FulfillDialog> createState() => _FulfillDialogState();
}

class _FulfillDialogState extends State<_FulfillDialog> {
  late final TextEditingController _date;
  final _amount = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _date = TextEditingController(
      text: CompanyDate.fromDateTime(DateTime.now()).iso,
    );
  }

  @override
  void dispose() {
    _date.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final initial =
        CompanyDate.tryParse(_date.text) ??
        CompanyDate.fromDateTime(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2040, 12, 31),
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() => _date.text = CompanyDate.fromDateTime(picked).iso);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quota = _text(widget.benefit['fulfillmentMode']) == 'quota';
    return AlertDialog(
      title: Text(quota ? '登记权益使用' : '登记权益完成'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _date,
              readOnly: true,
              onTap: _pick,
              decoration: const InputDecoration(labelText: '实际发生日期'),
            ),
            if (quota)
              TextField(
                controller: _amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '使用次数'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final amount = int.tryParse(_amount.text.trim());
            if (quota && (amount == null || amount <= 0)) return;
            Navigator.of(context).pop({
              'occurredOn': _date.text.trim(),
              if (quota) 'amount': amount,
            });
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(text, style: const TextStyle(color: PandoraColors.muted)),
  );
}

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(userMessageFor(error))));
}
