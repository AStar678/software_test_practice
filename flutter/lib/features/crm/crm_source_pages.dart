import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_labels.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

T? _firstOrNull<T>(Iterable<T> rows, bool Function(T row) test) {
  for (final row in rows) {
    if (test(row)) return row;
  }
  return null;
}

typedef _SourceRecord = ({String id, Map<String, Object?> fields,
  List<Map<String, Object?>> benefits, List<Map<String, Object?>> contributions});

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

class CrmSourceListPage extends ConsumerWidget {
  const CrmSourceListPage({super.key, required this.customerId, required this.sourceKey});
  final String customerId;
  final String sourceKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(crmCustomerProvider(customerId));
    if (customer.isLoading) {
      return const PandoraPage(title: '来源记录', showBack: true, child: LoadingView());
    }
    if (customer.hasError) {
      return PandoraPage(title: '来源记录', showBack: true,
          child: ErrorView(error: customer.error!, onRetry: () => ref.invalidate(crmCustomerProvider(customerId))));
    }
    final data = customer.asData?.value;
    if (data == null) {
      return const PandoraPage(title: '来源记录', showBack: true,
          child: EmptyView(message: '当前账号无权查看客户资料'));
    }
    final source = _firstOrNull(crmRows(data['sources']), (row) => row['sourceKey'] == sourceKey);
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
              key: PageStorageKey((customerId, sourceKey)),
              padding: const EdgeInsets.all(16),
              children: [
                for (final (index, record) in records.indexed)
                  ListTile(
                    title: Text('记录 ${index + 1}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/business/customers/$customerId/sources/${Uri.encodeComponent(sourceKey)}/records/${Uri.encodeComponent(record.id)}'),
                  ),
              ],
            ),
    );
  }
}

class CrmSourceRecordPage extends ConsumerWidget {
  const CrmSourceRecordPage({super.key, required this.customerId, required this.sourceKey, required this.recordId});
  final String customerId;
  final String sourceKey;
  final String recordId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(crmCustomerProvider(customerId));
    if (customer.isLoading) {
      return const PandoraPage(title: '来源详情', showBack: true, child: LoadingView());
    }
    if (customer.hasError) {
      return PandoraPage(title: '来源详情', showBack: true,
          child: ErrorView(error: customer.error!, onRetry: () => ref.invalidate(crmCustomerProvider(customerId))));
    }
    final data = customer.asData?.value;
    if (data == null) {
      return const PandoraPage(title: '来源详情', showBack: true,
          child: EmptyView(message: '当前账号无权查看客户资料'));
    }
    final source = _firstOrNull(crmRows(data['sources']), (row) => row['sourceKey'] == sourceKey);
    final records = source == null ? <_SourceRecord>[] : _records(source);
    final index = records.indexWhere((record) => record.id == recordId);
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
          subtitle: Text(crmSourceValue(entry.key, entry.value)));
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
