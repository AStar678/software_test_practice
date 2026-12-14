import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

class CrmFollowUpsPage extends ConsumerStatefulWidget {
  const CrmFollowUpsPage({super.key, required this.customerId});
  final String customerId;

  @override
  ConsumerState<CrmFollowUpsPage> createState() => _CrmFollowUpsPageState();
}

class _CrmFollowUpsPageState extends ConsumerState<CrmFollowUpsPage> {
  final rows = <Map<String, Object?>>[];
  var loaded = 0;
  var total = 0;
  var loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final page = await ref.read(crmApiProvider).get(
          '/customers/${widget.customerId}/follow-ups', {'limit': 20, 'offset': loaded});
      final items = crmRows(page['items']);
      if (!mounted) return;
      setState(() {
        rows.addAll(items);
        loaded += items.length;
        total = (page['total'] as num?)?.toInt() ?? rows.length;
        loading = false;
      });
    } catch (caught) {
      if (mounted) setState(() { error = caught; loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PandoraPage(
      title: '跟进日志',
      showBack: true,
      actions: [IconButton(tooltip: '刷新', icon: const Icon(Icons.refresh),
        onPressed: () { if (mounted) { setState(() { rows.clear(); loaded = 0; total = 0; }); _load(); } })],
      child: error != null && rows.isEmpty
          ? ErrorView(error: error!, onRetry: _load)
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (loading && rows.isEmpty) const LoadingView(label: '正在读取跟进日志'),
              if (!loading && rows.isEmpty) const EmptyView(message: '暂无跟进日志'),
              for (final row in rows) _TimelineEntry(row: row),
              if (loaded < total)
                Center(child: TextButton(
                  onPressed: loading ? null : _load,
                  child: loading ? const Text('正在加载') : const Text('加载更早的记录'),
                )),
            ]),
    );
  }
}

class _TimelineEntry extends StatelessWidget {
  const _TimelineEntry({required this.row});
  final Map<String, Object?> row;

  @override
  Widget build(BuildContext context) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 24, child: Column(children: [
        Container(width: 2, height: 18, color: Theme.of(context).dividerColor),
        const Icon(Icons.circle, size: 8),
        Container(width: 2, height: 52, color: Theme.of(context).dividerColor),
      ])),
      Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(crmText(row['authorName']).isEmpty ? '作者' : crmText(row['authorName']),
              style: Theme.of(context).textTheme.labelLarge),
          Text(crmText(row['createdAt']),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(crmText(row['body'])),
        ],
      ))),
    ]);
  }
}
