import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_error.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';
import 'crm_workspace_page.dart';

Future<bool> addCrmFollowUp(
  BuildContext context,
  WidgetRef ref,
  String id,
) async {
  final access = (customerId: id, category: 'follow_up', action: 'create');
  final epoch = ref.read(accountEpochProvider);
  bool authorized() =>
      ref.read(accountEpochProvider) == epoch &&
      ref.read(crmAccessProvider(access));
  if (!authorized()) return false;
  var body = '';
  var permissionLost = false;
  final text = await showDialog<String>(
    context: context,
    builder: (_) => Consumer(
      builder: (context, ref, child) {
        final allowed =
            ref.watch(accountEpochProvider) == epoch &&
            ref.watch(crmAccessProvider(access));
        permissionLost |= !allowed;
        return AlertDialog(
          title: const Text('新增跟进日志'),
          content: !permissionLost
              ? TextField(
                  autofocus: true,
                  maxLines: 5,
                  maxLength: 4000,
                  onChanged: (value) => body = value.trim(),
                  decoration: const InputDecoration(labelText: '跟进内容'),
                )
              : const Text('当前账号无权新增跟进日志'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
            if (!permissionLost)
              FilledButton(
                onPressed: () {
                  if (body.isNotEmpty && authorized()) {
                    Navigator.pop(context, body);
                  }
                },
                child: const Text('保存'),
              ),
          ],
        );
      },
    ),
  );
  if (!context.mounted || text == null || !authorized()) return false;
  final keys = ref.read(operationKeysProvider);
  final scope = 'crm-follow-up:create:$id';
  final path = '/customers/$id/follow-ups';
  final input = {'body': text};
  final key = keys.keyFor(
    scope: scope,
    method: 'POST',
    path: '/crm$path',
    body: input,
  );
  try {
    await ref.read(crmApiProvider).write('POST', path, input, key);
    keys.complete(scope);
    if (!context.mounted || !authorized()) return false;
    showSnack(context, '跟进日志已保存');
    return true;
  } catch (error) {
    if (context.mounted && authorized()) {
      showSnack(context, userMessageFor(error));
    }
    return false;
  }
}

/// The customer's inline follow-up timeline. It is placed directly in the customer detail list,
/// never in a nested scroll view. Each page is five rows; the offset advances by the number of
/// server rows consumed, while already seen ids are de-duplicated. New rows inserted at the head
/// can therefore shift offsets without duplicating or skipping older rows.
class CrmFollowUpTimeline extends ConsumerStatefulWidget {
  const CrmFollowUpTimeline({
    super.key,
    required this.customerId,
    this.accountEpoch = 0,
    this.refreshToken = 0,
  });
  final String customerId;
  final int accountEpoch;
  final int refreshToken;

  @override
  ConsumerState<CrmFollowUpTimeline> createState() =>
      CrmFollowUpTimelineState();
}

class CrmFollowUpTimelineState extends ConsumerState<CrmFollowUpTimeline> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  static const pageSize = 5;

  final List<Map<String, Object?>> _rows = [];
  final Set<String> _expanded = {};
  bool _loading = true;
  bool _hasMore = true;
  int _loaded = 0;
  int _total = 0;
  int _request = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch(reset: true));
  }

  @override
  void didUpdateWidget(covariant CrmFollowUpTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customerId != widget.customerId ||
        oldWidget.accountEpoch != widget.accountEpoch ||
        oldWidget.refreshToken != widget.refreshToken) {
      _request++;
      unawaited(_fetch(reset: true));
    }
  }

  @override
  void dispose() {
    _request++;
    super.dispose();
  }

  Future<void> refresh() => _fetch(reset: true);

  Future<void> loadMore() async {
    if (_loading || !_hasMore) return;
    await _fetch(reset: false);
  }

  String _idOf(Map<String, Object?> row) {
    final id = crmText(row['id']);
    if (id.isNotEmpty) return id;
    return '${crmText(row['createdAt'])}|${crmText(row['authorName'])}|${crmText(row['body'])}';
  }

  int _compareNewest(Map<String, Object?> left, Map<String, Object?> right) {
    final leftTime = DateTime.tryParse(crmText(left['createdAt']));
    final rightTime = DateTime.tryParse(crmText(right['createdAt']));
    var compared = leftTime != null && rightTime != null
        ? rightTime.compareTo(leftTime)
        : crmText(right['createdAt']).compareTo(crmText(left['createdAt']));
    if (compared != 0) return compared;
    return _idOf(right).compareTo(_idOf(left));
  }

  void _merge(List<Map<String, Object?>> items) {
    final seen = {for (final row in _rows) _idOf(row)};
    for (final item in items) {
      final id = _idOf(item);
      if (id.isNotEmpty && !seen.add(id)) continue;
      _rows.add(Map<String, Object?>.from(item));
    }
    _rows.sort(_compareNewest);
  }

  Future<void> _fetch({required bool reset}) async {
    if (!reset && (_loading || !_hasMore)) return;
    final ticket = ++_request;
    final epoch = ref.read(accountEpochProvider);
    final offset = reset ? 0 : _loaded;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _rows.clear();
        _expanded.clear();
        _loaded = 0;
        _total = 0;
        _hasMore = true;
      }
    });
    try {
      final page = await ref.read(crmApiProvider).get(
        '/customers/${widget.customerId}/follow-ups',
        {'limit': pageSize, 'offset': offset},
      );
      if (!mounted ||
          ticket != _request ||
          epoch != ref.read(accountEpochProvider)) {
        return;
      }
      if (!ref.read(
        crmAccessProvider((
          customerId: widget.customerId,
          category: 'follow_up',
          action: 'read',
        )),
      )) {
        return;
      }
      final items = crmRows(page['items']);
      setState(() {
        _merge(items);
        _loaded += items.length;
        _total = (page['total'] as num?)?.toInt() ?? _loaded;
        _hasMore = items.isNotEmpty && _loaded < _total;
        _loading = false;
      });
    } catch (caught) {
      if (!mounted ||
          ticket != _request ||
          epoch != ref.read(accountEpochProvider)) {
        return;
      }
      setState(() {
        _loading = false;
        _error = caught;
      });
    }
  }

  void _toggle(String id) {
    setState(() {
      if (!_expanded.remove(id)) _expanded.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading && _rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LoadingView(label: '正在读取跟进日志'),
      );
    }
    if (_error != null && _rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: ErrorView(error: _error!, onRetry: refresh),
      );
    }
    final entries = <Widget>[];
    for (final row in _rows) {
      final id = _idOf(row);
      entries.add(
        _TimelineEntry(
          row: row,
          id: id,
          expanded: _expanded.contains(id),
          onToggle: () => _toggle(id),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          ErrorView(error: _error!, title: '加载失败', onRetry: loadMore),
        ...entries,
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_hasMore)
          Center(
            child: TextButton(
              key: const ValueKey('crm-follow-ups-more'),
              onPressed: loadMore,
              child: const Text('加载更早的记录'),
            ),
          )
        else if (_rows.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 2, bottom: 12),
            child: Center(
              child: Text('没有更早的记录了', style: TextStyle(fontSize: 12)),
            ),
          ),
        if (_rows.isEmpty && !_loading && _error == null)
          const EmptyView(message: '暂无跟进日志'),
      ],
    );
  }
}

class _TimelineEntry extends ConsumerWidget {
  const _TimelineEntry({
    required this.row,
    required this.id,
    required this.expanded,
    required this.onToggle,
  });

  final Map<String, Object?> row;
  final String id;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zone = ref.watch(companyTimeZoneProvider);
    final created = DateTime.tryParse(crmText(row['createdAt']));
    final time = created == null
        ? crmText(row['createdAt'])
        : zone.formatDateTime(created);
    final theme = Theme.of(context);
    return KeyedSubtree(
      key: ValueKey('crm-follow-up-$id'),
      child: Stack(
        children: [
          Positioned(
            left: 11,
            top: 0,
            bottom: 0,
            child: Container(
              key: ValueKey('crm-follow-up-line-$id'),
              width: 2,
              color: theme.colorScheme.primary.withValues(alpha: 0.24),
            ),
          ),
          Positioned(
            left: 8,
            top: 4,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: 24),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        crmText(row['authorName']).isEmpty
                            ? '作者'
                            : crmText(row['authorName']),
                        style: theme.textTheme.labelLarge,
                      ),
                      Text(time, style: theme.textTheme.bodySmall),
                      const SizedBox(height: 6),
                      _FollowUpBody(
                        id: id,
                        body: crmText(row['body']),
                        expanded: expanded,
                        onToggle: onToggle,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FollowUpBody extends StatelessWidget {
  const _FollowUpBody({
    required this.id,
    required this.body,
    required this.expanded,
    required this.onToggle,
  });

  final String id;
  final String body;
  final bool expanded;
  final VoidCallback onToggle;

  static const _toggleWidth = 28.0;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final truncated = _overflows(
          body,
          constraints.maxWidth - _toggleWidth,
          style,
          scaler,
          direction,
        );
        final toggled = expanded || truncated;
        return Semantics(
          expanded: toggled ? expanded : null,
          child: InkWell(
            key: ValueKey('crm-follow-up-body-$id'),
            onTap: toggled ? onToggle : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    body,
                    maxLines: expanded ? null : 2,
                    overflow: expanded
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                  ),
                ),
                if (toggled)
                  SizedBox(
                    width: _toggleWidth,
                    height: 22,
                    child: Tooltip(
                      message: expanded ? '收起' : '展开',
                      child: Icon(
                        expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        key: ValueKey('crm-follow-up-toggle-$id'),
                        size: 20,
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

  static bool _overflows(
    String body,
    double width,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
  ) {
    if (width <= 0) return body.isNotEmpty;
    final painter = TextPainter(
      text: TextSpan(text: body, style: style),
      maxLines: 2,
      textDirection: direction,
      textScaler: scaler,
    )..layout(maxWidth: width);
    final exceeded = painter.didExceedMaxLines;
    painter.dispose();
    return exceeded;
  }
}
