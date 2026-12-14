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
    final details = crmRows(source['details']);
    final memberships = crmRows(source['memberships']);
    final legacy = crmRows(source['legacyHistory']);
    final labels = crmMap(source['fieldLabels']);
    return PandoraPage(
      title: crmText(source['name']).isEmpty ? '来源记录' : crmText(source['name']),
      showBack: true,
      child: details.isEmpty && memberships.isEmpty && legacy.isEmpty
          ? const EmptyView(message: '暂无来源记录')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (var index = 0; index < details.length; index++)
                  Builder(builder: (context) {
                    final detail = details[index];
                    final fields = crmMap(detail['fields']);
                    final preview = fields.entries.take(2)
                        .map((entry) => '${crmLabel(labels[entry.key] ?? entry.key)}：${entry.value}')
                        .join(' · ');
                    return ListTile(
                      leading: ListOrdinal(index + 1),
                      title: Text('记录 ${index + 1}'),
                      subtitle: preview.isEmpty ? null : Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/business/customers/$customerId/sources/${Uri.encodeComponent(sourceKey)}/records/${Uri.encodeComponent(crmText(detail['id']))}'),
                    );
                  }),
                for (final membership in memberships) _MembershipSummary(membership),
                for (final record in legacy)
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(crmText(record['title'])),
                    subtitle: Text('${crmText(record['businessDate'])} · ${crmLabel(record['status'])}'),
                  ),
              ],
            ),
    );
  }
}

class _MembershipSummary extends StatelessWidget {
  const _MembershipSummary(this.membership);
  final Map<String, Object?> membership;
  @override
  Widget build(BuildContext context) {
    final fields = crmMap(membership['fields']);
    return Card(child: ExpansionTile(
      title: Text(crmText(fields['membership_type']).isEmpty ? '会员记录' : crmText(fields['membership_type'])),
      subtitle: Text([crmText(fields['start_date']), crmText(fields['end_date'])]
          .where((value) => value.isNotEmpty).join(' — ')),
      children: [
        for (final entry in fields.entries)
          ListTile(dense: true, title: Text(crmLabel(entry.key)), subtitle: Text(crmText(entry.value))),
        for (final benefit in crmRows(membership['benefits']))
          ListTile(dense: true, title: Text(crmText(crmMap(benefit['fields'])['benefit_name']).isEmpty
              ? '会员权益' : crmText(crmMap(benefit['fields'])['benefit_name']))),
      ],
    ));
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
    final details = crmRows(source?['details']);
    final detail = _firstOrNull(details, (row) => row['id'] == recordId);
    if (source == null || detail == null) {
      return const PandoraPage(title: '来源详情', showBack: true,
          child: EmptyView(message: '该来源记录不存在或已无权查看'));
    }
    final labels = crmMap(source['fieldLabels']);
    final fields = crmMap(detail['fields']);
    return PandoraPage(
      title: crmText(source['name']).isEmpty ? '来源详情' : crmText(source['name']),
      showBack: true,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('记录 ${details.indexWhere((row) => row['id'] == recordId) + 1}',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final entry in fields.entries)
          ListTile(
            dense: true,
            title: Text(crmLabel(labels[entry.key] ?? entry.key)),
            subtitle: Text(crmText(entry.value)),
          ),
        if (fields.isEmpty) const EmptyView(message: '当前无可见字段'),
      ]),
    );
  }
}
