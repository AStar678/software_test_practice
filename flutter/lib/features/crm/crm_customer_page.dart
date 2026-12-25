import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/company/company_time.dart';
import '../../core/errors/app_error.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_follow_up_timeline.dart';
import 'crm_labels.dart';
import 'crm_contact_validation.dart';
import 'crm_profile_dialog.dart';
import 'crm_providers.dart';
import 'crm_store_summary.dart';
import 'crm_workspace_page.dart';

String _formatted(Object? value, String Function(DateTime instant) format) {
  final text = crmText(value);
  final instant = DateTime.tryParse(text);
  return instant == null ? text : format(instant);
}

String _storeTimeText(Object? value, CompanyTimeZone zone) {
  final text = crmText(value);
  if (text.isEmpty) return '未设置';
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return text;
  if (RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(text)) {
    return zone.formatDateTime(parsed);
  }
  // The store projection stores a wall-clock order time without a zone.
  return text.length >= 16
      ? text.substring(0, 16).replaceFirst('T', ' ')
      : text;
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
  final _storeTitle=GlobalKey();
  (String,int)? _expandedFor;
  String? _contactId;
  int _followUpRefreshToken = 0;
  final _followUpTimelineKey = GlobalKey<CrmFollowUpTimelineState>();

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
      _expandedFor=null;
      _contactId = null;
      _followUpRefreshToken++;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Map<String, Object?>? _visibleProjection(
    AsyncValue<Map<String, Object?>?> projection,
    int epoch,
  ) {
    final value = projection.value;
    return value != null && value['_accountEpoch'] == epoch ? value : null;
  }

  Future<void> load() async {
    try {
      final updated = ref.refresh(
        crmCustomerProvider(widget.customerId).future,
      );
      await updated;
    } catch (_) {
      // The provider surfaces the error on the page.
    }
  }

  /// Only the founder may maintain customer profiles; ordinary employees can be granted reads and
  /// follow-up creation only.
  Set<String> editableProfileFields(
    Map<String, Object?> data,
    Map<String, Object?> authority,
  ) {
    if (authority['founder'] != true) return const {};
    final readable = (data['readableProfileFields'] as List? ?? const [])
        .map((value) => value.toString())
        .toSet();
    return {
      for (final field in const [
        'kind',
        'name',
        'phone',
        'email',
        'profileSource',
        'remarks',
      ])
        if (readable.contains(field)) field,
    };
  }

  Future<void> edit(
    Map<String, Object?> data,
    Map<String, Object?> authority,
  ) async {
    final allowed = editableProfileFields(data, authority);
    if (allowed.isEmpty) return;
    final id = widget.customerId;
    final epoch = ref.read(accountEpochProvider);
    bool matches(
      Map<String, Object?>? current,
      Map<String, Object?>? summary,
    ) =>
        current != null &&
        summary != null &&
        current['rowVersion'] == data['rowVersion'] &&
        _sameFields(editableProfileFields(current, summary), allowed);
    Future<void> save(Map<String, Object?> changes) async {
      if (!mounted ||
          widget.customerId != id ||
          epoch != ref.read(accountEpochProvider) ||
          !matches(
            ref.read(crmCustomerProvider(id)).value,
            ref.read(crmSummaryViewProvider).value,
          )) {
        throw ApiException(
          kind: ApiErrorKind.conflict,
          message: '客户资料已刷新，请重新打开编辑',
        );
      }
      final keys = ref.read(operationKeysProvider);
      final scope = 'crm-customer:${widget.customerId}';
      final path = '/crm/customers/${widget.customerId}';
      final key = keys.keyFor(
        scope: scope,
        method: 'PATCH',
        path: path,
        body: changes,
      );

      await ref
          .read(crmApiProvider)
          .write(
            'PATCH',
            '/customers/${widget.customerId}',
            changes,
            key,
            version: (data['rowVersion'] as num).toInt(),
          );
      keys.complete(scope);
    }

    final changes = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => Consumer(
        builder: (context, ref, child) {
          final summary = ref.watch(crmSummaryViewProvider).value;
          final projection = ref.watch(crmCustomerProvider(id)).value;
          if (ref.watch(accountEpochProvider) != epoch) {
            return AlertDialog(
              content: const Text('账号已切换，请重新进入客户管理'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭'),
                ),
              ],
            );
          }
          if (summary == null || projection == null) {
            return const AlertDialog(content: Text('正在检查客户权限'));
          }
          if (!matches(projection, summary)) {
            return AlertDialog(
              content: const Text('客户资料已刷新，请重新打开编辑'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭'),
                ),
              ],
            );
          }
          return CrmProfileDialog(
            existing: data,
            fields: allowed,
            onSave: save,
          );
        },
      ),
    );
    if (changes != null &&
        changes.isNotEmpty &&
        mounted &&
        widget.customerId == id &&
        epoch == ref.read(accountEpochProvider)) {
      await load();
    }
  }

  Future<void> refreshDetail() async {
    await load();
    if (!mounted) return;
    setState(() => _followUpRefreshToken++);
  }

  Future<void> addFollowUp() async {
    final id = widget.customerId;
    final saved = await addCrmFollowUp(context, ref, id);
    if (!saved || !mounted || id != widget.customerId) return;
    if (ref.read(
      crmAccessProvider((
        customerId: id,
        category: 'follow_up',
        action: 'read',
      )),
    )) {
      setState(() => _followUpRefreshToken++);
      await load();
    }
  }

  Future<void> addContact() async {
    final id = widget.customerId;
    final epoch = ref.read(accountEpochProvider);
    String? createdId;
    Future<void> save(Map<String, Object?> values) async {
      if (!mounted ||
          id != widget.customerId ||
          epoch != ref.read(accountEpochProvider) ||
          ref.read(crmSummaryViewProvider).value?['founder'] != true) {
        throw ApiException(kind: ApiErrorKind.forbidden, message: '权限已变化，请刷新');
      }
      final keys = ref.read(operationKeysProvider);
      final scope = 'crm-contact:create:$id';
      final path = '/crm/customers/$id/contacts';
      final key = keys.keyFor(
        scope: scope,
        method: 'POST',
        path: path,
        body: values,
      );

      final created = await ref
          .read(crmApiProvider)
          .write('POST', '/customers/$id/contacts', values, key);
      keys.complete(scope);
      createdId = crmText(created['id']);
    }

    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _ContactDialog(save),
    );
    if (result == null ||
        !mounted ||
        id != widget.customerId ||
        epoch != ref.read(accountEpochProvider)) {
      return;
    }
    setState(() => _contactId = createdId);
    await load();
  }

  Map<String, Object?> _visibleContact(
    Map<String, Object?> contact,
    Set<String> readable,
  ) {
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
    String format(Object? value) => _formatted(value, zone.formatDateTime);
    if (authority == null) {
      if (summary.hasError && !summary.isLoading) {
        return PandoraPage(
          title: '客户详情',
          showBack: true,
          child: ErrorView(
            error: summary.error!,
            onRetry: () => ref.invalidate(crmSummaryProvider),
          ),
        );
      }
      return const PandoraPage(
        title: '客户详情',
        showBack: true,
        child: LoadingView(),
      );
    }
    if (authority['entryVisible'] != true ||
        !crmCustomerNameReadable(authority, widget.customerId, now)) {
      return const PandoraPage(
        title: '客户详情',
        showBack: true,
        child: EmptyView(message: '当前账号无权访问客户管理'),
      );
    }
    if (projection.hasError) {
      return PandoraPage(
        title: '客户详情',
        showBack: true,
        child: ErrorView(error: projection.error!, onRetry: load),
      );
    }
    final data = _visibleProjection(projection, epoch);
    if (data == null) {
      return const PandoraPage(
        title: '客户详情',
        showBack: true,
        child: LoadingView(),
      );
    }
    final readProfile = crmReadableProfileFields(
      authority,
      widget.customerId,
      now,
    );
    final readContacts = crmReadableContactFields(
      authority,
      widget.customerId,
      now,
    );
    final contacts =
        [
      for (final contact in crmRows(data['contacts']))
        _visibleContact(contact, readContacts),
            ]
            .where(
              (contact) =>
                  contact.keys.any((key) => key != 'id' && key != 'rowVersion'),
            )
            .toList();
    final contactId = contacts.isEmpty
        ? null
        : contacts.any((item) => crmText(item['id']) == _contactId)
        ? _contactId!
        : crmText(contacts.first['id']);
    Map<String, Object?>? contact;
    if (contactId != null) {
      for (final item in contacts) {
        if (crmText(item['id']) == contactId) {
          contact = item;
          break;
        }
      }
    }
    final storeVisible = crmVisibleStoreSummary(
      authority,
      widget.customerId,
      data,
      now,
    );
    final taskReadable = ref.watch(
      crmAccessProvider((
        customerId: widget.customerId,
        category: 'customer_task',
        action: 'read',
      )),
      );
    final canCreateTask = authority['founder'] == true;
    final canReadFollowUp = ref.watch(
      crmAccessProvider((
        customerId: widget.customerId,
        category: 'follow_up',
        action: 'read',
      )),
    );
    final canAddFollowUp = ref.watch(
      crmAccessProvider((
        customerId: widget.customerId,
        category: 'follow_up',
        action: 'create',
      )),
    );
    final tasks = crmRows(data['tasks']);
    final canEdit = editableProfileFields(data, authority).isNotEmpty;
    final kind = readProfile.contains('kind') ? crmText(data['kind']) : '';
    final personal = kind == 'personal';
    final canAddContact = authority['founder'] == true && kind == 'company';
    return PandoraPage(
      title: crmText(data['name']),
      showBack: true,
      actions: [
        if (canEdit)
          IconButton(
            tooltip: '编辑客户资料',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(data, authority),
          ),
        IconButton(
          tooltip: '刷新客户详情',
          icon: const Icon(Icons.refresh),
          onPressed: refreshDetail,
        ),
      ],
      child: PageStorage(
        bucket: storage,
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.extentAfter <= 240) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _followUpTimelineKey.currentState?.loadMore();
              });
            }
            return false;
          },
          child: RefreshIndicator(
            onRefresh: refreshDetail,
            child: ListView(
        key: const PageStorageKey('customer-detail'),
        physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
          const _SectionTitle('基础信息'),
          if (readProfile.contains('name') && data.containsKey('name'))
            _InfoRow(personal ? '姓名' : '名称', crmText(data['name'])),
          if (personal || kind.isEmpty) ...[
                  if (readProfile.contains('phone') &&
                      data.containsKey('phone'))
              _InfoRow('电话', crmText(data['phone'])),
                  if (readProfile.contains('email') &&
                      data.containsKey('email'))
              _InfoRow('邮箱', crmText(data['email'])),
          ],
                if (readProfile.contains('profileSource') &&
                    data.containsKey('profileSource'))
            _InfoRow('来源', crmText(data['profileSource'])),
                if (readProfile.contains('remarks') &&
                    data.containsKey('remarks'))
            _InfoRow('备注', crmText(data['remarks'])),
                if (readProfile.contains('createdAt') &&
                    data.containsKey('createdAt'))
            _InfoRow('创建时间', format(data['createdAt'])),
                if (contacts.isNotEmpty || canAddContact) ...[
            const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(child: _SectionTitle('联系人')),
                      if (canAddContact)
                        TextButton.icon(
                          key: const ValueKey('crm-add-contact'),
                          onPressed: addContact,
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('新增联系人'),
                        ),
                    ],
                  ),
                  if (contacts.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey('crm-contact-$contactId'),
                      initialValue: contactId,
                      decoration: const InputDecoration(labelText: '选择联系人'),
                      items: [
                        for (var i = 0; i < contacts.length; i++)
                          DropdownMenuItem(
                            value: crmText(contacts[i]['id']),
                            child: Text(_contactLabel(contacts[i], i)),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _contactId = value ?? ''),
            ),
            if (contact != null) ...[
                      if (readContacts.contains('phone') &&
                          contact.containsKey('phone'))
                _InfoRow('电话', crmText(contact['phone'])),
                      if (readContacts.contains('email') &&
                          contact.containsKey('email'))
                _InfoRow('邮箱', crmText(contact['email'])),
            ],
                  ] else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('暂无联系人'),
                    ),
          ],
          if(storeVisible.isNotEmpty)
            _storeSection(storeVisible,zone,epoch)
          else const SizedBox.shrink(),
          if (taskReadable || canCreateTask) ...[
            const Divider(),
                  Row(
                    children: [
              const Expanded(child: _SectionTitle('任务')),
                      if (taskReadable)
                        TextButton(
                          onPressed: () => context.push(
                            '/business/customers/${widget.customerId}/tasks',
                          ),
                          child: const Text('更多'),
                        ),
                      if (canCreateTask)
                        TextButton.icon(
                onPressed: () async {
                            await context.push(
                              '/tasks/new?customerId=${Uri.encodeComponent(widget.customerId)}',
                            );
                  if (mounted) unawaited(load());
                          },
                          icon: const Icon(Icons.add),
                          label: const Text('新建任务'),
                        ),
                    ],
                  ),
                  if (taskReadable && tasks.isEmpty)
                    const Text('暂无关联任务')
                  else if (taskReadable)
                    for (final task in tasks.take(1))
                      ListTile(
              title: Text(crmText(task['title'])),
                        subtitle: Text(
                          [
                            crmTaskStateLabel(crmText(task['executionState'])),
                if (task['overdue'] == true) '已逾期',
                            if (crmText(task['dueAt']).isNotEmpty)
                              format(task['dueAt']),
                            if (crmText(task['dueDate']).isNotEmpty)
                              crmText(task['dueDate']),
                          ].where((value) => value.isNotEmpty).join(' · '),
                        ),
              trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(
                          '/business/customers/${widget.customerId}/tasks/${Uri.encodeComponent(crmText(task['taskId']))}',
                        ),
            ),
          ],
          if (canReadFollowUp || canAddFollowUp) ...[
            const Divider(),
                  Row(
                    children: [
              const Expanded(child: _SectionTitle('跟进日志')),
                      if (canAddFollowUp)
                        TextButton.icon(
                          onPressed: addFollowUp,
                          icon: const Icon(Icons.add),
                          label: const Text('新增跟进'),
                        ),
                    ],
                  ),
                  if (canReadFollowUp)
                    CrmFollowUpTimeline(
                      key: _followUpTimelineKey,
                      customerId: widget.customerId,
                      accountEpoch: epoch,
                      refreshToken: _followUpRefreshToken,
            ),
          ],
        ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _storeSection(
    Map<String, Object?> store,
    CompanyTimeZone zone,
    int epoch,
  ) {
    final expanded = _expandedFor == (widget.customerId, epoch);
    final id = widget.customerId;
    void toggle({bool returnToTitle = false}) {
      setState(() => _expandedFor = expanded ? null : (id, epoch));
      if (returnToTitle) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              widget.customerId != id ||
              ref.read(accountEpochProvider) != epoch ||
              _expandedFor != null) {
            return;
          }
          final target = _storeTitle.currentContext;
          if (target != null) Scrollable.ensureVisible(target, alignment: 0.05);
        });
      }
    }

    final status = switch (store['membershipStatus']) {
      'expired' => '已到期',
      'active' => '有效',
      _ => null,
    };
    final theme = Theme.of(context);
    final heading = Semantics(
      key: _storeTitle,
      button: true,
      expanded: expanded,
      child: InkWell(
        onTap: () => toggle(),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              const Expanded(child: _SectionTitle('额外信息')),
              Text(
                expanded ? '收起' : '展开',
                style: TextStyle(color: theme.colorScheme.primary),
              ),
              Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ],
          ),
        ),
      ),
    );
    if (!expanded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              if (status != null)
                Text(
                  status,
                  style: TextStyle(
                    color: status == '已到期' ? theme.colorScheme.error : null,
                  ),
                ),
              if (crmText(store['paidTotal']).trim().isNotEmpty)
                Text('累计实付 ${store['paidTotal']} 元'),
            ],
          ),
        ],
      );
    }
    final widgets = <Widget>[heading];
    Widget metric(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
    Widget metrics(List<Widget> items) => LayoutBuilder(
      builder: (context, constraints) {
        final vertical =
            constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(16) > 20;
        if (vertical) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: item,
                ),
            ],
          );
        }
        return Wrap(spacing: 20, runSpacing: 12, children: items);
      },
    );
    String shown(Object? value) =>
        crmText(value).isEmpty ? '未设置' : crmText(value);
    String money(Object? value) =>
        crmText(value).isEmpty ? '未设置' : '${crmText(value)} 元';
    String count(Object? value, String unit) =>
        crmText(value).isEmpty ? '未设置' : '${crmText(value)} $unit';
    String date(Object? value) {
      final text = crmText(value);
      if (text.isEmpty) return '未设置';
      return text.length >= 10 ? text.substring(0, 10) : text;
    }

    if (store.containsKey('memberExpiry') ||
        status != null ||
        store.containsKey('memberNote')) {
      widgets.add(
        Row(
          children: [
            const Expanded(child: _SubHeading('会员情况')),
            if (status != null)
              Chip(
                label: Text(status),
                backgroundColor: status == '已到期'
                    ? theme.colorScheme.errorContainer
                    : null,
              ),
          ],
        ),
      );
      if (store.containsKey('memberExpiry')) {
        widgets.add(
          Wrap(
            spacing: 12,
            children: [const Text('会员到期日'), Text(date(store['memberExpiry']))],
          ),
        );
      }
      if (store.containsKey('memberNote')) {
        widgets.add(_InfoRow('会员备注', shown(store['memberNote'])));
      }
    }
    final benefits = <Widget>[
      if (store.containsKey('memberSaved'))
        metric('累计已省', money(store['memberSaved'])),
      if (store.containsKey('activityCount'))
        metric('参与活动', count(store['activityCount'], '次')),
      if (store.containsKey('noWinCount'))
        metric('未中奖', count(store['noWinCount'], '次')),
    ];
    if (benefits.isNotEmpty) {
      widgets.addAll([
        const Divider(),
        const _SubHeading('已享权益及活动'),
        metrics(benefits),
      ]);
    }
    final totals = <Widget>[
      if (store.containsKey('paidTotal'))
        metric('累计实付', money(store['paidTotal'])),
      if (store.containsKey('paidOrderCount'))
        metric('已支付', count(store['paidOrderCount'], '笔')),
    ];
    final spending = <Widget>[
      if (store.containsKey('latestOrderAt'))
        _InfoRow('最近下单时间', _storeTimeText(store['latestOrderAt'], zone)),
    ];
    final latest = store['latestOrder'];
    if (latest is Map) {
      if (latest.containsKey('goodsInfo')) {
        spending.add(_InfoRow('最近订单商品', shown(latest['goodsInfo'])));
      }
      if (latest.containsKey('paidAmount')) {
        spending.add(_InfoRow('最近订单实付金额', money(latest['paidAmount'])));
      }
      if (latest.containsKey('orderStatus')) {
        spending.add(_InfoRow('最近订单状态', shown(latest['orderStatus'])));
      }
    }
    if (totals.isNotEmpty || spending.isNotEmpty) {
      widgets.addAll([
        const Divider(),
        const _SubHeading('消费情况'),
        if (totals.isNotEmpty) metrics(totals),
        if (totals.isNotEmpty && spending.isNotEmpty) const Divider(),
        ...spending,
      ]);
    }
    widgets.add(
      TextButton.icon(
        onPressed: () => toggle(returnToTitle: true),
        icon: const Icon(Icons.expand_less),
        label: const Text('收起额外信息'),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
  }

  String _contactLabel(Map<String, Object?> contact, int index) {
    final name = crmText(contact['name']);
    if (name.isNotEmpty) return name;
    final phone = crmText(contact['phone']);
    if (phone.isNotEmpty) return phone;
    final email = crmText(contact['email']);
    if (email.isNotEmpty) return email;
    final title = crmText(contact['title']);
    if (title.isNotEmpty) return title;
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

class _SubHeading extends StatelessWidget {
  const _SubHeading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 2),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _ContactDialog extends StatefulWidget {
  const _ContactDialog(this.save);
  final CrmSubmit save;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog>
    with CrmFormSubmission<_ContactDialog> {
  final name = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('新增联系人'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const ValueKey('crm-contact-name'),
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: '姓名'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? '请输入联系人姓名' : null,
            ),
            TextFormField(
              key: const ValueKey('crm-contact-phone'),
              controller: phone,
              validator: (value) => validateContact('phone', value),
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '电话'),
            ),
            TextFormField(
              key: const ValueKey('crm-contact-email'),
              controller: email,
              validator: (value) => validateContact('email', value),
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '邮箱'),
            ),
            if (failure != null) Text(failure!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: saving
            ? null
            : () {
                if (!(form.currentState?.validate() ?? false)) return;
                submit({
                  'name': name.text.trim(),
                  'phone': phone.text.trim(),
                  'email': email.text.trim(),
                }, widget.save);
              },
        child: const Text('保存'),
      ),
    ],
  );
}
