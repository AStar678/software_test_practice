import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/company/company_time.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_labels.dart';
import 'crm_providers.dart';
import 'crm_visibility.dart';
import 'crm_workspace_page.dart';

T? _firstOrNull<T>(Iterable<T> rows, bool Function(T row) test) {
  for (final row in rows) {
    if (test(row)) return row;
  }
  return null;
}

typedef _SourceRecord = ({String id, Map<String, Object?> fields,
  List<Map<String, Object?>> benefits, List<Map<String, Object?>> contributions});

String _sourceValue(String key, Object? value, CompanyTimeZone zone) {
  final formatted = crmSourceValue(key, value);
  final raw = value?.toString() ?? '';
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}').hasMatch(raw)) {
    return formatted;
  }
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return formatted;
  if (RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(raw)) {
    return zone.formatDateTime(parsed);
  }
  // A stored date-time without a zone is already the source's local wall time.
  return raw.substring(0, 16).replaceFirst('T', ' ');
}

List<_SourceRecord> _records(Map<String, Object?> source) => [
  if (crmMap(source['summary']).isNotEmpty)
    (id: 'summary', fields: crmMap(source['summary']), benefits: const [], contributions: const []),
  for (final row in crmRows(source['details']))
    (id: crmText(row['id']), fields: crmMap(row['fields']), benefits: const [], contributions: const []),
  for (final row in crmRows(source['memberships']))
    (id: 'membership:${row['id']}', fields: crmMap(row['fields']),
      benefits: crmRows(row['benefits']), contributions: const []),
  for (final row in crmRows(source['legacyHistory']))
    (id: 'history:${row['id']}', fields: {
      if (row.containsKey('title')) 'record_title': row['title'],
      if (row.containsKey('businessDate')) 'record_date': row['businessDate'],
      if (row.containsKey('status')) 'record_status': row['status'],
    }, benefits: const [], contributions: crmRows(row['contributions'])),
];

Map<String, Object?>? _visibleSource(WidgetRef ref, String customerId,
    String sourceKey, Map<String, Object?> data) {
  final raw = _firstOrNull(
      crmRows(data['sources']), (row) => row['sourceKey'] == sourceKey);
  if (raw == null) return null;
  final authority = ref.watch(crmSummaryViewProvider).value;
  final now = ref.watch(crmGrantClockProvider).value;
  if (authority == null) return raw;
  return crmVisibleSource(raw, crmReadableSourceFields(
      authority, customerId, sourceKey, now));
}

class CrmSourceListPage extends ConsumerStatefulWidget {
  const CrmSourceListPage({super.key, required this.customerId, required this.sourceKey});
  final String customerId;
  final String sourceKey;

  @override
  ConsumerState<CrmSourceListPage> createState() => _CrmSourceListPageState();
}

class _CrmSourceListPageState extends ConsumerState<CrmSourceListPage>
    with WidgetsBindingObserver {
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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final epoch = ref.watch(accountEpochProvider);
    final customer = ref.watch(crmCustomerProvider(widget.customerId));
    final summary = ref.watch(crmSummaryViewProvider);
    if (summary.value == null) {
      return PandoraPage(title: '来源记录', showBack: true,
          child: summary.hasError
              ? ErrorView(error: summary.error!, onRetry: () => ref.invalidate(crmSummaryProvider))
              : const LoadingView());
    }
    final raw = customer.value;
    final data = raw != null && raw['_accountEpoch'] == epoch ? raw : null;
    if (customer.hasError) {
      return PandoraPage(title: '来源记录', showBack: true,
          child: ErrorView(error: customer.error!, onRetry: () => ref.invalidate(crmCustomerProvider(widget.customerId))));
    }
    if (data == null) {
      if (customer.isLoading || raw != null) {
        return const PandoraPage(title: '来源记录', showBack: true, child: LoadingView());
      }
      return const PandoraPage(title: '来源记录', showBack: true,
          child: EmptyView(message: '当前账号无权查看客户资料'));
    }
    final source = _visibleSource(ref, widget.customerId, widget.sourceKey, data);
    if (source == null) {
      return const PandoraPage(title: '来源记录', showBack: true,
          child: EmptyView(message: '当前无可见来源记录'));
    }
    final records = _records(source);
    return PandoraPage(
      title: crmText(source['name']).isEmpty ? '来源记录' : crmText(source['name']),
      showBack: true,
      child: records.isEmpty
          ? const EmptyView(message: '暂无来源记录')
          : ListView(
              key: PageStorageKey((widget.customerId, widget.sourceKey)),
              padding: const EdgeInsets.all(16),
              children: [
                for (final (index, record) in records.indexed)
                  ListTile(
                    title: Text('记录 ${index + 1}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/business/customers/${widget.customerId}/sources/${Uri.encodeComponent(widget.sourceKey)}/records/${Uri.encodeComponent(record.id)}'),
                  ),
              ],
            ),
    );
  }
}

class CrmSourceRecordPage extends ConsumerStatefulWidget {
  const CrmSourceRecordPage({super.key, required this.customerId, required this.sourceKey, required this.recordId});
  final String customerId;
  final String sourceKey;
  final String recordId;

  @override
  ConsumerState<CrmSourceRecordPage> createState() => _CrmSourceRecordPageState();
}

class _CrmSourceRecordPageState extends ConsumerState<CrmSourceRecordPage>
    with WidgetsBindingObserver {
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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zone = ref.watch(companyTimeZoneProvider);
    final epoch = ref.watch(accountEpochProvider);
    final customer = ref.watch(crmCustomerProvider(widget.customerId));
    final summary = ref.watch(crmSummaryViewProvider);
    if (summary.value == null) {
      return PandoraPage(title: '来源详情', showBack: true,
          child: summary.hasError
              ? ErrorView(error: summary.error!, onRetry: () => ref.invalidate(crmSummaryProvider))
              : const LoadingView());
    }
    final raw = customer.value;
    final data = raw != null && raw['_accountEpoch'] == epoch ? raw : null;
    if (customer.hasError) {
      return PandoraPage(title: '来源详情', showBack: true,
          child: ErrorView(error: customer.error!, onRetry: () => ref.invalidate(crmCustomerProvider(widget.customerId))));
    }
    if (data == null) {
      if (customer.isLoading || raw != null) {
        return const PandoraPage(title: '来源详情', showBack: true, child: LoadingView());
      }
      return const PandoraPage(title: '来源详情', showBack: true,
          child: EmptyView(message: '当前账号无权查看客户资料'));
    }
    final source = _visibleSource(ref, widget.customerId, widget.sourceKey, data);
    final records = source == null ? <_SourceRecord>[] : _records(source);
    final index = records.indexWhere((record) => record.id == widget.recordId);
    if (source == null || index < 0) {
      return const PandoraPage(title: '来源详情', showBack: true,
          child: EmptyView(message: '该来源记录不存在或已无权查看'));
    }
    final labels = crmMap(source['fieldLabels']);
    final record = records[index];
    Iterable<Widget> fields(Map<String, Object?> values) sync* {
      for (final entry in values.entries) {
        yield ListTile(dense: true,
          title: Text(crmText(labels[entry.key]).isEmpty
              ? crmSourceFieldLabels[entry.key] ?? '资料' : crmText(labels[entry.key])),
          subtitle: Text(_sourceValue(entry.key, entry.value, zone)));
      }
    }
    return PandoraPage(
      title: crmText(source['name']).isEmpty ? '来源详情' : crmText(source['name']),
      showBack: true,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('记录 ${index + 1}',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...fields(record.fields),
        for (final benefit in record.benefits) ...[
          const Divider(),
          ...fields(crmMap(benefit['fields'])),
          for (final fulfillment in crmRows(benefit['fulfillments'])) ...[
            const Divider(),
            ...fields(crmMap(fulfillment['fields'])),
          ],
        ],
        for (final row in record.contributions)
          ListTile(dense: true, title: Text(row['role'] == 'owner' ? '负责人' : '参与者'),
              subtitle: Text(crmText(row['employeeName']))),
      ]),
    );
  }
}
