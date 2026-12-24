import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/company/company_time.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/read_context.dart';
import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../home/presentation/home_providers.dart';
import '../../shell/entry_badges.dart';
import '../../tasks/domain/task_record.dart';
import '../../tasks/presentation/task_providers.dart';
import '../domain/approval_request.dart';

/// 我的申请与待我审核：服务端分页，先过滤后计数；打开详情才做裁决。
class ApprovalsPage extends ConsumerStatefulWidget {
  const ApprovalsPage({super.key});

  @override
  ConsumerState<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsTabState {
  List<ApprovalRequest> items = const [];
  int total = 0;
  int? nextOffset = 0;
  bool loading = false;
  Object? error;
  int generation = 0;
}

class _ApprovalsPageState extends ConsumerState<ApprovalsPage> {
  int _tab = 0;
  final Map<int, _ApprovalsTabState> _tabs = {
    0: _ApprovalsTabState(),
    1: _ApprovalsTabState(),
  };

  @override
  void initState() {
    super.initState();
    unawaited(_load(0, reset: true));
    unawaited(_load(1, reset: true));
  }

  Future<void> _load(int tab, {required bool reset}) async {
    final state = _tabs[tab]!;
    if (state.loading) return;
    if (tab == 1 && reset) ref.read(reviewBadge.notifier).refresh();
    final generation = reset ? state.generation + 1 : state.generation;
    setState(() {
      state.loading = true;
      state.error = null;
      state.generation = generation;
      if (reset) {
        state.items = const [];
        state.nextOffset = 0;
      }
    });
    try {
      final page = await ref
          .read(approvalsApiProvider)
          .list(
            mine: tab == 0 ? 'applicant' : 'reviewer',
            limit: 20,
            offset: reset ? 0 : (state.nextOffset ?? 0),
          );
      if (!mounted || state.generation != generation) return;
      setState(() {
        final merged = <String, ApprovalRequest>{};
        for (final item in [...state.items, ...page.items]) {
          merged[item.requestId] = item;
        }
        state.items = merged.values.toList();
        state.total = page.total;
        state.nextOffset = page.nextOffset;
        state.loading = false;
      });
    } catch (error) {
      if (!mounted || state.generation != generation) return;
      setState(() {
        state.loading = false;
        state.error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _tabs[_tab]!;
    return PandoraPage(
      title: '申请与审核',
      showBack: true,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('我的申请')),
                ButtonSegment(value: 1, label: Text('待我审核')),
              ],
              selected: {_tab},
              onSelectionChanged: (selection) {
                setState(() => _tab = selection.first);
                if (_tabs[_tab]!.items.isEmpty && !_tabs[_tab]!.loading) {
                  unawaited(_load(_tab, reset: true));
                }
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text(
                  '共 ${state.total} 条',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: PandoraColors.muted),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '刷新',
                  onPressed: () => _load(_tab, reset: true),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          Expanded(child: _buildList(state)),
        ],
      ),
    );
  }

  Widget _buildList(_ApprovalsTabState state) {
    if (state.error != null && state.items.isEmpty) {
      return ErrorView(
        error: state.error!,
        onRetry: () => _load(_tab, reset: true),
      );
    }
    if (state.items.isEmpty) {
      return state.loading
          ? const LoadingView()
          : EmptyView(message: _tab == 0 ? '还没有提交过申请' : '没有待你审核的申请');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: state.items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index >= state.items.length) {
          if (state.nextOffset != null) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: OutlinedButton(
                onPressed: state.loading
                    ? null
                    : () => _load(_tab, reset: false),
                child: Text(state.loading ? '加载中…' : '加载更多'),
              ),
            );
          }
          return const SizedBox.shrink();
        }
        final request = state.items[index];
        return _ApprovalTile(
          request: request,
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    ApprovalDetailPage(requestId: request.requestId),
              ),
            );
            if (mounted) {
              unawaited(_load(_tab, reset: true));
            }
          },
        );
      },
    );
  }
}

class _ApprovalTile extends StatelessWidget {
  const _ApprovalTile({required this.request, required this.onTap});

  final ApprovalRequest request;
  final VoidCallback onTap;

  Color get _statusColor => switch (request.status) {
    'pending' => PandoraColors.pending,
    'approved' || 'direct' => PandoraColors.completed,
    'rejected' || 'expired' => PandoraColors.overdue,
    'withdrawn' => PandoraColors.muted,
    _ => PandoraColors.muted,
  };

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 申请类型先于任务名称出现，打开详情前即可确认在审什么。
                    _ApplicationTypeChip(label: request.kindLabel),
                    const SizedBox(height: 8),
                    Text(
                      request.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(
                          label: request.statusLabel,
                          color: _statusColor,
                        ),
                        if (request.applicableDeadline != null &&
                            request.isPending)
                          Text(
                            '截止 ${request.applicableDeadline!.toLocal()}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: PandoraColors.muted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 申请类型标识：列表和详情共用，用填充色和粗体与审核状态徽标区分。
class _ApplicationTypeChip extends StatelessWidget {
  const _ApplicationTypeChip({required this.label, this.large = false});

  final String label;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: large ? 14 : 9,
        vertical: large ? 7 : 4,
      ),
      decoration: BoxDecoration(
        color: PandoraColors.petal,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: PandoraColors.brand.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.description_outlined,
            size: large ? 18 : 14,
            color: PandoraColors.brand,
          ),
          const SizedBox(width: 6),
          Text(
            '申请类型',
            style: TextStyle(
              fontSize: large ? 12 : 11,
              fontWeight: FontWeight.w500,
              color: PandoraColors.muted,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            key: const ValueKey('approval-application-type-label'),
            style: TextStyle(
              fontSize: large ? 16 : 13,
              fontWeight: FontWeight.w700,
              color: PandoraColors.brand,
            ),
          ),
        ],
      ),
    );
  }
}

/// 申请详情：当前审核人看专用 diff，申请人看自身提议与结果，旁观者只看安全摘要。
class ApprovalDetailPage extends ConsumerStatefulWidget {
  const ApprovalDetailPage({
    super.key,
    required this.requestId,
    this.readContext = const NormalReadContext(),
    this.showWithdrawAction = true,
  });

  final String requestId;
  final ReadContext readContext;
  final bool showWithdrawAction;

  @override
  ConsumerState<ApprovalDetailPage> createState() => _ApprovalDetailPageState();
}

class _ApprovalDetailPageState extends ConsumerState<ApprovalDetailPage> {
  ApprovalRequest? _request;
  Object? _error;
  bool _loading = true;
  bool _deciding = false;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final request = await ref
          .read(approvalsApiProvider)
          .detail(widget.requestId);
      if (!mounted) return;
      setState(() {
        _request = request;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  String? _nameOf(ApprovalRequest request, String? id) {
    if (id == null) return null;
    for (final person in request.participants) {
      if (person.id == id) return person.displayName;
    }
    return null;
  }

  Future<void> _decide(String decision) async {
    final request = _request;
    if (request == null) return;
    String? comment;
    if (decision == 'reject') {
      final controller = TextEditingController();
      comment = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('拒绝申请'),
          content: TextField(
            controller: controller,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '拒绝意见（必填）',
              alignLabelWithHint: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text('拒绝'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (comment == null || comment.isEmpty) return;
    }
    setState(() {
      _deciding = true;
      _actionError = null;
    });
    try {
      final keys = ref.read(operationKeysProvider);
      final key = keys.keyFor(
        scope: 'approval:${request.requestId}',
        method: 'PATCH',
        path: '/approval-requests/${request.requestId}',
        body: {'decision': decision, 'comment': ?comment},
      );
      final result = await ref
          .read(approvalsApiProvider)
          .decide(
            requestId: request.requestId,
            decision: decision,
            idempotencyKey: key,
            comment: comment,
          );
      keys.complete('approval:${request.requestId}');
      if (!mounted) return;
      ref.read(taskTableRevisionProvider.notifier).markChanged();
      ref.read(reviewBadge.notifier).refresh(afterWrite: true);
      ref.invalidate(taskDetailProvider(request.taskId));
      ref.invalidate(homeDataProvider);
      setState(() => _deciding = false);
      showSnack(
        context,
        result.deadlineExpired
            ? (result.message ?? '申请已到截止时间失效')
            : result.appliedDirectly
            ? '申请已直接生效'
            : switch (decision) {
                'approve' => '已批准',
                'reject' => '已拒绝',
                _ => '已撤销',
              },
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deciding = false;
        _actionError = error is ApiException
            ? userMessageFor(error)
            : '操作失败，请重试';
      });
      // 服务端可能已改变状态：重读申请，旧按钮不复活。
      await _load();
    }
  }

  /// 审核人按申请类型看到不同的对比区：创建直接呈现提议，完成先讲业务结果，
  /// 其余类型只列服务端返回的实际变化字段。
  List<Widget> _audienceSections(
    ApprovalRequest request,
    CompanyTimeZone zone,
    String? userId,
  ) {
    final sections = <Widget>[];
    if (request.kind == 'complete') {
      sections.add(_CompletionOutcome(request: request));
    }
    if (request.isReviewer(userId)) {
      sections.addAll(_reviewerSections(request, zone));
    } else if (request.applicantId == userId) {
      sections.addAll(_applicantSections(request, zone));
    }
    return sections;
  }

  List<Widget> _reviewerSections(
    ApprovalRequest request,
    CompanyTimeZone zone,
  ) {
    final sections = <Widget>[];
    if (request.kind == 'create') {
      // 新建申请没有旧版，直接展示获授权的提议；不显示空对比。
      return _proposalSection(
        request,
        zone,
        heading: '本次新建提议',
        emptyMessage: '本次提议暂不可查看。',
      );
    }
    if (request.kind == 'complete') {
      if (request.diff.isNotEmpty) {
        sections.addAll(_diffSection(request));
      } else if (_hasBaseVersion(request) && request.baseVersion == null) {
        sections.addAll(const [
          SizedBox(height: 10),
          Text(
            '原有效版本不可查看，暂不展示字段变化。',
            style: TextStyle(color: PandoraColors.muted),
          ),
        ]);
      } else {
        sections.addAll(const [
          SizedBox(height: 10),
          Text(
            '本次完成申请没有字段级差异，业务结果以上方说明为准。',
            style: TextStyle(color: PandoraColors.muted),
          ),
        ]);
      }
      sections.addAll(_completionNoteSection(request));
    } else if (request.diff.isNotEmpty) {
      sections.addAll(_diffSection(request));
    } else if (!_hasBaseVersion(request)) {
      sections.addAll(
        _proposalSection(
          request,
          zone,
          heading: '本次提议（无旧版可对比）',
          emptyMessage: '本次提议暂不可查看。',
        ),
      );
    } else if (request.baseVersion == null) {
      sections.addAll(const [
        SizedBox(height: 10),
        Text(
          '原有效版本不可查看，暂不展示字段变化。',
          style: TextStyle(color: PandoraColors.muted),
        ),
      ]);
    } else {
      sections.addAll([
        const SizedBox(height: 10),
        Text(
          _emptyDiffExplanation(request.kind),
          style: const TextStyle(color: PandoraColors.muted),
        ),
      ]);
    }
    if (request.baseVersion != null) {
      sections.add(const SizedBox(height: 8));
      sections.add(
        _VersionExpansion(
          title: '展开原有效版本',
          version: request.baseVersion!,
          request: request,
          zone: zone,
        ),
      );
    }
    if (request.baseVersion != null && request.proposedVersion != null) {
      sections.add(
        _VersionExpansion(
          title: '展开本次完整提议',
          version: request.proposedVersion!,
          request: request,
          zone: zone,
        ),
      );
    }
    return sections;
  }

  List<Widget> _applicantSections(
    ApprovalRequest request,
    CompanyTimeZone zone,
  ) {
    final sections = <Widget>[
      const SizedBox(height: 10),
      Text('本次提交内容', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
    ];
    if (request.proposedVersion == null) {
      sections.add(
        const Text('无提议内容', style: TextStyle(color: PandoraColors.muted)),
      );
    } else {
      sections.add(
        _VersionDetails(
          version: request.proposedVersion!,
          request: request,
          zone: zone,
        ),
      );
    }
    if (request.kind == 'complete') {
      sections.addAll(_completionNoteSection(request));
    }
    return sections;
  }

  List<Widget> _proposalSection(
    ApprovalRequest request,
    CompanyTimeZone zone, {
    required String heading,
    required String emptyMessage,
  }) {
    final sections = <Widget>[
      const SizedBox(height: 10),
      Text(heading, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
    ];
    if (request.proposedVersion == null) {
      sections.add(
        Text(emptyMessage, style: const TextStyle(color: PandoraColors.muted)),
      );
    } else {
      sections.add(
        _VersionDetails(
          version: request.proposedVersion!,
          request: request,
          zone: zone,
        ),
      );
    }
    return sections;
  }

  List<Widget> _diffSection(ApprovalRequest request) => [
    const SizedBox(height: 10),
    const Text('逐字段原上新下', style: TextStyle(fontWeight: FontWeight.w600)),
    const SizedBox(height: 6),
    for (final diff in request.diff) _DiffRow(diff: diff, request: request),
  ];

  /// 完成说明只认服务端带 kind=complete 的记录；缺失时如实提示，不伪造对比。
  List<Widget> _completionNoteSection(ApprovalRequest request) {
    final note = request.completionNote;
    return [
      const SizedBox(height: 12),
      Text('完成说明', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      Text(
        note ?? '提交人未提供完成说明。',
        key: const ValueKey('approval-completion-note'),
        style: note == null
            ? const TextStyle(color: PandoraColors.muted)
            : null,
      ),
    ];
  }

  String _emptyDiffExplanation(String kind) => switch (kind) {
    'change' => '本次修改申请没有可比较的字段变化，任务资料保持不变。',
    'reschedule' => '本次排期调整申请没有可比较的排期变化。',
    'progress' => '本次进展更新申请没有可比较的字段变化。',
    'reopen' => '本次重开申请没有可比较的字段变化。',
    'handover' => '本次任务交接申请没有可比较的字段变化。',
    _ => '本次申请没有可比较的字段变化。',
  };

  @override
  Widget build(BuildContext context) {
    final zone = ref.watch(companyTimeZoneProvider);
    final request = _request;
    final me = ref.watch(currentUserProvider);
    // 完成说明已在专用区展示时，不再在通用记录里重复；旁观者仍看到授权记录。
    final completionNoteShown =
        request != null &&
        request.kind == 'complete' &&
        request.completionNote != null &&
        (request.isReviewer(me?.id) || request.applicantId == me?.id);
    return PandoraPage(
      title: '申请详情',
      showBack: true,
      child: _loading
          ? const LoadingView()
          : _error != null
          ? ErrorView(error: _error!, onRetry: _load)
          : request == null
          ? const EmptyView(message: '申请不存在或无权查看')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _ApplicationTypeChip(
                    label: request.kindLabel,
                    large: true,
                  ),
                ),
                const SizedBox(height: 10),
                // 任务名称单独展示，避免与申请类型或审核状态混为一谈。
                Text(
                  request.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text(
                      '审核状态',
                      style: TextStyle(
                        fontSize: 12,
                        color: PandoraColors.muted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    StatusBadge(
                      label: request.statusLabel,
                      color: request.isPending
                          ? PandoraColors.pending
                          : (request.status == 'rejected' ||
                                    request.status == 'expired'
                                ? PandoraColors.overdue
                                : PandoraColors.completed),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _MetaRow(
                  label: '申请人',
                  value: _nameOf(request, request.applicantId) ?? '未知',
                ),
                _MetaRow(
                  label: '当前审核人',
                  value: _nameOf(request, request.currentReviewerId) ?? '未指定',
                ),
                if (request.createdAt != null)
                  _MetaRow(
                    label: '提交时间',
                    value: zone.formatDateTime(request.createdAt!),
                  ),
                if (request.applicableDeadline != null)
                  _MetaRow(
                    label: '有效截止',
                    value: zone.formatDateTime(request.applicableDeadline!),
                  ),
                if (request.applicantId == me?.id &&
                    request.exemptionReason != null)
                  _MetaRow(label: '免审原因', value: request.exemptionReason!),
                ..._audienceSections(request, zone, me?.id),
                if (request.comment != null &&
                    request.comment!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('处理意见', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(request.comment!),
                ],
                if (request.message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    request.message!,
                    style: const TextStyle(color: PandoraColors.overdue),
                  ),
                ],
                if (_actionError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _actionError!,
                    style: const TextStyle(color: PandoraColors.overdue),
                  ),
                ],
                const SizedBox(height: 16),
                if (!widget.readContext.businessWritesAllowed)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      '当前为只读浏览，业务操作请回到本人正常入口办理。',
                      style: TextStyle(color: PandoraColors.muted),
                    ),
                  ),
                if (request.taskDeleted)
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 8),
                    child: Text(
                      '任务已删除，申请仅可查看，无法继续处理。',
                      style: TextStyle(color: PandoraColors.overdue),
                    ),
                  ),
                if (widget.readContext.businessWritesAllowed &&
                    request.isPending &&
                    !request.taskDeleted &&
                    request.isReviewer(me?.id) &&
                    request.canApproveBy(me?.id))
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _deciding
                              ? null
                              : () => _decide('approve'),
                          child: const Text('批准'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _deciding ? null : () => _decide('reject'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: PandoraColors.overdue,
                          ),
                          child: const Text('拒绝'),
                        ),
                      ),
                    ],
                  ),
                if (widget.showWithdrawAction &&
                    widget.readContext.businessWritesAllowed &&
                    request.isPending &&
                    !request.taskDeleted &&
                    request.applicantId == me?.id)
                  OutlinedButton(
                    onPressed: _deciding ? null : () => _decide('withdraw'),
                    child: const Text('撤销申请'),
                  ),
                if (widget.readContext.businessWritesAllowed &&
                    !request.isPending &&
                    !request.taskDeleted &&
                    request.kind == 'create' &&
                    request.applicantId == me?.id &&
                    const {
                      'rejected',
                      'withdrawn',
                      'expired',
                    }.contains(request.status) &&
                    request.proposedVersion != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _CreationResubmitPage(request: request),
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('修改并重提'),
                    ),
                  ),
                if (!request.isPending)
                  const Text(
                    '该申请已处理完毕，旧操作不可重复执行。',
                    style: TextStyle(color: PandoraColors.muted, fontSize: 12),
                  ),
                const SizedBox(height: 16),
                if (request.records.any(
                  (record) =>
                      !(completionNoteShown && record.kind == 'complete'),
                )) ...[
                  Text('申请记录', style: Theme.of(context).textTheme.titleSmall),
                  for (final record in request.records)
                    if (!(completionNoteShown && record.kind == 'complete'))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          record.body,
                          style: const TextStyle(
                            color: PandoraColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                ],
              ],
            ),
    );
  }
}

extension _ApprovalAudience on ApprovalRequest {
  bool isReviewer(String? userId) =>
      userId != null && currentReviewerId == userId;

  /// 仅当前有权审核人且申请仍待审时提供裁决按钮。
  bool canApproveBy(String? userId) => isPending && isReviewer(userId);
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: const TextStyle(color: PandoraColors.muted, fontSize: 12),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

/// 完成申请的业务结果：无论有没有字段差异，都先说明通过后的任务状态。
class _CompletionOutcome extends StatelessWidget {
  const _CompletionOutcome({required this.request});

  final ApprovalRequest request;

  String get _outcome => switch (request.status) {
    'approved' || 'direct' => '该申请已通过，任务已标记为已完成并生效。',
    'pending' => '批准后，任务将标记为已完成并生效。',
    _ => '该申请未生效，任务不会因此标记为已完成。',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PandoraColors.mint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: PandoraColors.completed.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '业务结果',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(_outcome, key: const ValueKey('approval-completion-outcome')),
        ],
      ),
    );
  }
}

class _DiffRow extends StatelessWidget {
  const _DiffRow({required this.diff, required this.request});

  final FieldDiff diff;
  final ApprovalRequest request;

  String _names(String raw, bool before) {
    final ids = raw.split(',').where((value) => value.isNotEmpty).toList();
    if (ids.isEmpty) return '（空）';
    if (diff.field == 'assigneeIds') {
      final names = {
        for (final person in request.participants)
          person.id: person.displayName,
      };
      return [
        for (var i = 0; i < ids.length; i++)
          '${i + 1}. ${names[ids[i]] ?? ids[i]}',
      ].join('\n');
    }
    if (diff.field == 'tagIds') {
      final version = before ? request.baseVersion : request.proposedVersion;
      final tags = {
        for (final tag in version?.tags ?? const <TaskTag>[]) tag.id: tag.name,
      };
      return [
        for (var i = 0; i < ids.length; i++)
          '${i + 1}. ${tags[ids[i]] ?? ids[i]}',
      ].join('\n');
    }
    return raw.isEmpty ? '（空）' : raw;
  }

  @override
  Widget build(BuildContext context) {
    final before = _names(diff.before, true);
    final after = _names(diff.after, false);
    final orderOnly =
        diff.isOrderedSet &&
        diff.before
            .split(',')
            .toSet()
            .difference(diff.after.split(',').toSet())
            .isEmpty &&
        diff.after
            .split(',')
            .toSet()
            .difference(diff.before.split(',').toSet())
            .isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PandoraColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                diff.label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              if (orderOnly) ...[
                const SizedBox(width: 6),
                const Text(
                  '仅顺序变化',
                  style: TextStyle(fontSize: 11, color: PandoraColors.pending),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '原：$before',
            style: const TextStyle(
              color: PandoraColors.muted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 2),
          Text('新：$after', style: const TextStyle(fontSize: 12, height: 1.4)),
        ],
      ),
    );
  }
}

class _VersionDetails extends StatelessWidget {
  const _VersionDetails({
    required this.version,
    required this.request,
    required this.zone,
  });

  final TaskRecord version;
  final ApprovalRequest request;
  final CompanyTimeZone zone;

  String get _assignees {
    if (version.assigneeIds.isEmpty) return '（空）';
    final names = {
      for (final person in request.participants) person.id: person.displayName,
    };
    return [
      for (var index = 0; index < version.assigneeIds.length; index++)
        '${index + 1}. ${names[version.assigneeIds[index]] ?? version.assigneeIds[index]}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetaRow(label: '标题', value: version.title),
        if (version.description.isNotEmpty)
          _MetaRow(label: '说明', value: version.description),
        _MetaRow(
          label: '紧急程度',
          value: PandoraColors.priorityLabel(version.priority),
        ),
        _MetaRow(label: '排期', value: version.scheduleText(zone)),
        _MetaRow(label: '截止', value: version.deadlineText(zone)),
        _MetaRow(label: '负责人', value: _assignees),
        if (version.tags.isNotEmpty)
          _MetaRow(
            label: '标签',
            value: version.tags.map((tag) => tag.name).join('、'),
          ),
        if (version.acceptanceCriteria.isNotEmpty)
          _MetaRow(label: '完成标准', value: version.acceptanceCriteria),
        if (version.progressNote.isNotEmpty)
          _MetaRow(label: '进展', value: version.progressNote),
      ],
    );
  }
}

class _VersionExpansion extends StatelessWidget {
  const _VersionExpansion({
    required this.title,
    required this.version,
    required this.request,
    required this.zone,
  });

  final String title;
  final TaskRecord version;
  final ApprovalRequest request;
  final CompanyTimeZone zone;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(title, style: const TextStyle(fontSize: 13)),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _VersionDetails(version: version, request: request, zone: zone),
        ],
      ),
    );
  }
}

bool _hasBaseVersion(ApprovalRequest request) =>
    request.baseVersion != null ||
    (request.baseVersionId != null && request.baseVersionId!.trim().isNotEmpty);

class _CreationResubmitPage extends ConsumerStatefulWidget {
  const _CreationResubmitPage({required this.request});
  final ApprovalRequest request;
  @override
  ConsumerState<_CreationResubmitPage> createState() =>
      _CreationResubmitPageState();
}

class _CreationResubmitPageState extends ConsumerState<_CreationResubmitPage> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _reason;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final proposed = widget.request.proposedVersion!;
    _title = TextEditingController(text: proposed.title);
    _description = TextEditingController(text: proposed.description);
    _reason = TextEditingController();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason.text.trim();
    if (_title.text.trim().isEmpty ||
        _description.text.trim().isEmpty ||
        reason.isEmpty) {
      setState(() => _error = '请填写名称、说明和重提原因。');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final proposed = widget.request.proposedVersion!;
      final task = await ref
          .read(tasksApiProvider)
          .detail(widget.request.taskId);
      if (task.rowVersion <= 0) throw StateError('无法读取任务当前版本');
      final keys = ref.read(operationKeysProvider);
      final path = '/tasks/${widget.request.taskId}';
      final payload = <String, Object?>{
        'command': 'change',
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'acceptanceCriteria': proposed.acceptanceCriteria,
        'priority': proposed.priority,
        'allDay': proposed.allDay,
        'assigneeIds': proposed.assigneeIds,
        'tagIds': proposed.tagIds,
        'parentTaskId': proposed.parentTaskId,
        'reason': '创建申请修改重提：$reason',
      };
      if (proposed.allDay) {
        payload['startDate'] = proposed.startDate;
        payload['dueDate'] = proposed.dueDate;
      } else {
        payload['startAt'] = proposed.startAt?.toUtc().toIso8601String();
        payload['dueAt'] = proposed.dueAt?.toUtc().toIso8601String();
      }
      final key = keys.keyFor(
        scope: 'resubmit:${widget.request.taskId}',
        method: 'PATCH',
        path: path,
        body: payload,
      );
      await ref
          .read(tasksApiProvider)
          .change(
            id: widget.request.taskId,
            command: 'change',
            payload: payload,
            idempotencyKey: key,
          );
      keys.complete('resubmit:${widget.request.taskId}');
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已重新提交创建申请')));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = userMessageFor(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PandoraPage(
      title: '修改并重提',
      showBack: true,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('重提会创建新的申请记录，旧申请保持原结果。'),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            maxLength: 80,
            decoration: const InputDecoration(labelText: '任务名称'),
          ),
          TextField(
            controller: _description,
            minLines: 3,
            maxLines: 8,
            maxLength: 5000,
            decoration: const InputDecoration(
              labelText: '任务说明',
              alignLabelWithHint: true,
            ),
          ),
          TextField(
            controller: _reason,
            minLines: 2,
            maxLines: 4,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: '重提原因',
              alignLabelWithHint: true,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: PandoraColors.overdue),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? '提交中…' : '重新提交'),
          ),
        ],
      ),
    );
  }
}
