import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_error.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_access_view.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

Future<bool> addCrmFollowUp(BuildContext context, WidgetRef ref, String id) async {
  final access = (customerId: id, category: 'follow_up', action: 'create');
  final epoch = ref.read(accountEpochProvider);
  bool authorized() => ref.read(accountEpochProvider) == epoch &&
      ref.read(crmAccessProvider(access));
  if (!authorized()) return false;
  var body = '';
  var permissionLost = false;
  final text = await showDialog<String>(context: context,
    builder: (_) => Consumer(builder: (context, ref, child) {
      final allowed = ref.watch(accountEpochProvider) == epoch &&
          ref.watch(crmAccessProvider(access));
      permissionLost |= !allowed;
      return AlertDialog(
        title: const Text('新增跟进日志'),
        content: !permissionLost ? TextField(
          autofocus: true,
          maxLines: 5,
          maxLength: 4000,
          onChanged: (value) => body = value.trim(),
          decoration: const InputDecoration(labelText: '跟进内容'),
        ) : const Text('当前账号无权新增跟进日志'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          if (!permissionLost) FilledButton(onPressed: () {
            if (body.isNotEmpty && authorized()) Navigator.pop(context, body);
          }, child: const Text('保存')),
        ],
      );
    }),
  );
  if (!context.mounted || text == null || !authorized()) return false;
  final keys = ref.read(operationKeysProvider);
  final scope = 'crm-follow-up:create:$id';
  final path = '/customers/$id/follow-ups';
  final input = {'body': text};
  final key = keys.keyFor(scope: scope, method: 'POST', path: '/crm$path', body: input);
  try {
    await ref.read(crmApiProvider).write('POST', path, input, key);
    keys.complete(scope);
    if (!context.mounted || !authorized()) return false;
    showSnack(context, '跟进日志已保存');
    return true;
  } catch (error) {
    if (context.mounted && authorized()) showSnack(context, userMessageFor(error));
    return false;
  }
}

class CrmFollowUpsPage extends StatelessWidget {
  const CrmFollowUpsPage({super.key, required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context) => CrmAccessView(
    access: (customerId: customerId, category: 'follow_up', action: 'read'),
    title: '跟进日志', child: _FollowUpTimeline(customerId: customerId),
  );
}

class _FollowUpTimeline extends ConsumerStatefulWidget {
  const _FollowUpTimeline({required this.customerId});
  final String customerId;

  @override
  ConsumerState<_FollowUpTimeline> createState() => _FollowUpTimelineState();
}

class _FollowUpTimelineState extends ConsumerState<_FollowUpTimeline> {
  final rows = <Map<String, Object?>>[];
  var loaded = 0;
  var total = 0;
  var loading = true;
  Object? error;
  int request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    final current = ++request;
    setState(() {
      loading = true;
      error = null;
      if (refresh) {
        rows.clear();
        loaded = 0;
        total = 0;
      }
    });
    try {
      final page = await ref.read(crmApiProvider).get(
          '/customers/${widget.customerId}/follow-ups', {'limit': 20, 'offset': loaded});
      final items = crmRows(page['items']);
      if (!mounted || current != request) return;
      setState(() {
        rows.addAll(items);
        loaded += items.length;
        total = (page['total'] as num?)?.toInt() ?? rows.length;
        loading = false;
      });
    } catch (caught) {
      if (mounted && current == request) {
        setState(() {
        error = caught;
        loading = false;
        rows.clear();
        loaded = 0;
        total = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = ref.watch(crmAccessProvider(
      (customerId: widget.customerId, category: 'follow_up', action: 'create')));
    return PandoraPage(
      title: '跟进日志',
      showBack: true,
      actions: [
        if (canCreate) IconButton(tooltip: '新增跟进日志', icon: const Icon(Icons.add),
          onPressed: () async {
            final saved = await addCrmFollowUp(context, ref, widget.customerId);
            if (saved && mounted) {
              ref.invalidate(crmCustomerProvider(widget.customerId));
              await _load(refresh: true);
            }
          }),
        IconButton(tooltip: '刷新', icon: const Icon(Icons.refresh),
          onPressed: () => _load(refresh: true)),
      ],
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

class _TimelineEntry extends ConsumerWidget {
  const _TimelineEntry({required this.row});
  final Map<String, Object?> row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zone = ref.watch(companyTimeZoneProvider);
    final created = DateTime.tryParse(crmText(row['createdAt']));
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
          Text(created == null ? crmText(row['createdAt']) : zone.formatDateTime(created),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(crmText(row['body'])),
        ],
      ))),
    ]);
  }
}
