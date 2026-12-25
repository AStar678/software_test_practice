import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/company/company_date.dart';
import '../../../core/company/company_time.dart';
import '../../../core/company/date_picker_bounds.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/fading_name_text.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/domain/employee_user.dart';
import '../../crm/crm_providers.dart';
import '../../crm/crm_workspace_page.dart';
import '../../home/presentation/home_providers.dart';
import '../../people/domain/person_summary.dart';
import '../../tags/presentation/tag_selector.dart';
import '../../tags/presentation/tags_providers.dart';
import '../domain/task_record.dart';
import 'assignee_picker.dart';
import 'task_providers.dart';
import 'task_review.dart';

const Set<String> _scheduleFields = {
  'allDay',
  'startAt',
  'dueAt',
  'startDate',
  'dueDate',
};

const List<({String color, String label})> _inlineTagPalette = [
  (color: '#F6D5D2', label: '珊瑚红'),
  (color: '#FBE3CB', label: '蜜杏'),
  (color: '#F8EFC8', label: '麦黄'),
  (color: '#DCEEE0', label: '青瓷'),
  (color: '#D8EAF4', label: '湖蓝'),
  (color: '#E4DEF3', label: '雾紫'),
  (color: '#F2DFE9', label: '藕粉'),
  (color: '#E4E7EC', label: '石灰'),
];

Color _tagColor(String hex) =>
    Color(int.parse('FF${hex.substring(1)}', radix: 16));

class TaskCreatePage extends StatelessWidget {
  const TaskCreatePage({super.key, this.parentId, this.customerId});

  final String? parentId;
  final String? customerId;

  @override
  Widget build(BuildContext context) {
    return TaskFormPage(initialParentId: parentId, initialCustomerId: customerId);
  }
}

class TaskEditPage extends ConsumerWidget {
  const TaskEditPage({super.key, required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(taskDetailProvider(taskId));
    return detail.when(
      data: (task) => TaskFormPage(existing: task),
      loading: () => const Scaffold(body: LoadingView()),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('编辑任务')),
        body: ErrorView(
          error: error,
          onRetry: () => ref.invalidate(taskDetailProvider(taskId)),
        ),
      ),
    );
  }
}

/// 创建普通任务与字段敏感编辑共用表单。
/// 新建与常规编辑都不写完成标准/抽象任务/百分比；编辑只提交服务端允许的字段。
class TaskFormPage extends ConsumerStatefulWidget {
  const TaskFormPage({super.key, this.existing, this.initialParentId,
      this.initialCustomerId});

  final TaskRecord? existing;
  final String? initialParentId;
  final String? initialCustomerId;

  @override
  ConsumerState<TaskFormPage> createState() => _TaskFormPageState();
}

class _TaskFormPageState extends ConsumerState<TaskFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _progressController = TextEditingController();
  final _reasonController = TextEditingController();

  List<PersonSummary> _candidates = const [];
  List<TaskTag> _tagCatalog = const [];
  List<PersonSummary> _assignees = const [];
  List<TaskTag> _selectedTags = const [];
  String? _parentTaskId;
  String? _customerId;
  String? _customerName;
  bool _customerChanged = false;
  TaskRecord? _lastUnprojectedTask;
  bool _parentUnavailable = false;
  bool _parentChanged = false;

  bool _allDay = false;
  CompanyDate? _allDayStart;
  CompanyDate? _allDayEnd;
  DateTime? _startAt;
  DateTime? _dueAt;

  String _priority = 'medium';
  bool _dirty = false;
  bool _saving = false;
  bool _defaultAssigneeApplied = false;
  bool _loadingMeta = true;
  bool _metadataReady = false;
  late final int _epoch;
  bool get _current => _epoch == ref.read(accountEpochProvider);
  String? _error;
  String? _conflictHint;

  TaskRecord? get _existing => widget.existing;
  bool get _isCreate => _existing == null;
  Set<String> get _editableFields => _existing?.editableFields ?? const {};
  bool get _onlySchedule =>
      !_isCreate &&
      _editableFields.isNotEmpty &&
      _editableFields.every(_scheduleFields.contains);

  bool _can(String field) {
    // 新建不写完成标准或进展；完成标准字段保留在 DTO 与授权审核中，表单不再写入。
    if (field == 'acceptanceCriteria') return false;
    if (_isCreate) {
      return field != 'progressNote';
    }
    if (_onlySchedule) return _scheduleFields.contains(field);
    return _editableFields.contains(field);
  }

  CompanyTimeZone get _zone => ref.read(companyTimeZoneProvider);

  @override
  void initState() {
    super.initState();
    _epoch = ref.read(accountEpochProvider);
    _seedFromExisting();
    unawaited(_loadMetadata());
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _progressController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _seedFromExisting() {
    final existing = _existing;
    final user = ref.read(currentUserProvider);
    final businessDate = ref.read(workspaceClockProvider).businessDate;
    if (existing == null) {
      _allDay = false;
      _startAt = _zone.at(businessDate, hour: 9);
      _dueAt = _zone.at(businessDate, hour: 18);
      _parentTaskId = widget.initialParentId;
      _customerId = widget.initialCustomerId;
      if (user != null && user.defaultsSelfAsAssignee) {
        _assignees = [
          PersonSummary(
            id: user.id,
            displayName: user.displayName,
            departmentName: user.departmentName,
            teamName: user.teamName,
            positionName: user.positionName,
          ),
        ];
      }
      return;
    }
    _titleController.text = existing.title;
    _descriptionController.text = existing.description;
    _progressController.text = existing.progressNote;
    _priority = existing.priority;
    _parentTaskId = existing.parentTaskId;
    _customerId = existing.customerId;
    _customerName = existing.customerName;
    _parentUnavailable = existing.parentUnavailable;
    final participants = {
      for (final person in existing.participants) person.id: person,
    };
    _assignees = [
      for (final id in existing.assigneeIds)
        PersonSummary(
          id: id,
          displayName: participants[id]?.displayName ?? '负责人',
          positionName: null,
        ),
    ];
    _selectedTags = List<TaskTag>.from(existing.tags);
    if (existing.allDay &&
        existing.allDayStart != null &&
        existing.allDayEnd != null) {
      _allDay = true;
      _allDayStart = existing.allDayStart;
      _allDayEnd = existing.allDayEnd;
    } else {
      _allDay = false;
      _startAt = existing.startAt == null
          ? _zone.at(ref.read(workspaceClockProvider).businessDate, hour: 9)
          : _zone.toLocal(existing.startAt!);
      _dueAt = existing.dueAt == null
          ? _zone.at(ref.read(workspaceClockProvider).businessDate, hour: 18)
          : _zone.toLocal(existing.dueAt!);
    }
  }

  Future<void> _loadMetadata() async {
    try {
      final api = ref.read(tasksApiProvider);
      final results = await Future.wait<Object>([
        api.assigneeCandidates(purpose: _isCreate ? 'create' : 'edit'),
        api.tags(),
      ]);
      if (!mounted || !_current) return;
      final candidates = results[0] as List<PersonSummary>;
      final tags = results[1] as List<TaskTag>;
      final known = {for (final person in candidates) person.id: person};
      setState(() {
        _candidates = candidates
            .where((person) => person.id.isNotEmpty)
            .toList();
        _tagCatalog = tags;
        _assignees = [
          for (final person in _assignees)
            if (known[person.id] != null && _can('assigneeIds'))
              known[person.id]!
            else
              person,
        ];
        if (_isCreate && _assignees.isNotEmpty) _defaultAssigneeApplied = true;
        _loadingMeta = false;
        _metadataReady = true;
      });
      if (_isCreate && _customerId != null) {
        try {
          final customer = await ref.read(crmApiProvider)
              .get('/customers/$_customerId');
          if (mounted && _current) {
            setState(() => _customerName = crmText(customer['name']));
          }
        } catch (_) {
          if (mounted && _current) setState(() => _customerId = null);
        }
      }
    } catch (error) {
      if (!mounted || !_current) return;
      setState(() {
        _loadingMeta = false;
        _error = error is ApiException ? userMessageFor(error) : '员工与标签加载失败';
      });
    }
  }

  bool get _hasFieldEdits {
    final existing = _existing;
    if (existing == null) return true;
    if (_can('title') && _titleController.text.trim() != existing.title) {
      return true;
    }
    if (_can('description') &&
        _descriptionController.text.trim() != existing.description) {
      return true;
    }
    if (_can('priority') && _priority != existing.priority) return true;
    if (_can('assigneeIds') &&
        _assignees.map((p) => p.id).join(',') !=
            existing.assigneeIds.join(',')) {
      return true;
    }
    if (_can('tagIds') &&
        _selectedTagIds.join(',') != existing.tagIds.join(',')) {
      return true;
    }
    if (_can('progressNote') &&
        _progressController.text.trim() != existing.progressNote) {
      return true;
    }
    if (_parentChanged && _can('parentTaskId')) return true;
    if (_customerChanged && _can('customerId')) return true;
    if (_scheduleChanged(existing)) return true;
    return false;
  }

  List<String> get _selectedTagIds => [for (final tag in _selectedTags) tag.id];

  bool _scheduleChanged(TaskRecord existing) {
    if (!_can('allDay')) return false;
    if (_allDay != existing.allDay) return true;
    if (_allDay) {
      final start = _allDayStart?.iso;
      final end = _allDayEnd?.iso;
      return start != existing.startDate || end != existing.dueDate;
    }
    final start = _startAt?.toUtc().toIso8601String();
    final due = _dueAt?.toUtc().toIso8601String();
    return start != existing.startAt?.toIso8601String() ||
        due != existing.dueAt?.toIso8601String();
  }

  String? _validateSchedule() {
    final businessDate = ref.read(workspaceClockProvider).businessDate;
    if (_allDay) {
      final start = _allDayStart;
      final end = _allDayEnd;
      if (start == null || end == null) return '请选择开始和结束日期';
      if (end.isBefore(start)) return '结束日期不得早于开始日期';
      if (_isCreate && start.isBefore(businessDate)) return '新建任务不能选择今天之前的日期';
      return null;
    }
    final start = _startAt;
    final due = _dueAt;
    if (start == null || due == null) return '请选择开始和结束时间';
    if (due.isBefore(start)) return '截止时间不得早于开始时间';
    if (_isCreate && _zone.dateOf(start.toUtc()).isBefore(businessDate)) {
      return '新建任务不能选择今天之前的日期';
    }
    return null;
  }

  Future<void> _createInlineTag() async {
    if (ref.read(currentUserProvider)?.isFounder != true) return;
    var name = '';
    var selectedColor = _inlineTagPalette.first.color;
    var validation = '';
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('新建公司标签'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                onChanged: (value) => name = value,
                maxLength: 40,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 8),
              const Text('颜色'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in _inlineTagPalette)
                    ChoiceChip(
                      label: Text(entry.label),
                      avatar: CircleAvatar(
                        backgroundColor: _tagColor(entry.color),
                        radius: 7,
                      ),
                      selected: selectedColor == entry.color,
                      onSelected: (_) =>
                          setDialogState(() => selectedColor = entry.color),
                    ),
                ],
              ),
              if (validation.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    validation,
                    style: const TextStyle(color: PandoraColors.overdue),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final value = name.trim();
                if (value.isEmpty) {
                  setDialogState(() => validation = '名称不能为空');
                  return;
                }
                if (value.runes.length > 40) {
                  setDialogState(() => validation = '名称最多40字');
                  return;
                }
                if (_tagCatalog.any((tag) => tag.name == value)) {
                  setDialogState(() => validation = '同名标签已存在');
                  return;
                }
                Navigator.of(dialogContext).pop(value);
              },
              child: const Text('创建并选中'),
            ),
          ],
        ),
      ),
    );
    if (value == null || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final body = {'name': value, 'color': selectedColor};
    final key = keys.keyFor(
      scope: 'tag:new',
      method: 'POST',
      path: '/tags',
      body: body,
    );
    try {
      final tag = await ref
          .read(tagsApiProvider)
          .create(name: value, color: selectedColor, idempotencyKey: key);
      keys.complete('tag:new');
      if (!mounted) return;
      setState(() {
        _tagCatalog = [..._tagCatalog, tag];
        _selectedTags = [..._selectedTags, tag];
        _dirty = true;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userMessageFor(error));
    }
  }

  bool get _canDeleteTask {
    final task = _existing;
    final me = ref.read(currentUserProvider);
    return task != null &&
        task.published &&
        me != null &&
        (me.id == task.businessOwnerId || me.id == task.originalCreatorId);
  }

  Future<void> _deleteTask() async {
    final task = _existing;
    if (task == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除任务？'),
        content: const Text('任务会从日历、看板和候选中消失；通知、申请、评论和日志仍会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: PandoraColors.overdue,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final keys = ref.read(operationKeysProvider);
    final scope = 'task-delete:${task.id}';
    final key = keys.keyFor(
      scope: scope,
      method: 'DELETE',
      path: '/tasks/${task.id}',
      body: const {},
    );
    try {
      await ref
          .read(tasksApiProvider)
          .delete(
            id: task.id,
            rowVersion: task.rowVersion,
            idempotencyKey: key,
          );
      keys.complete(scope);
      if (!mounted) return;
      ref.read(taskTableRevisionProvider.notifier).markChanged();
      ref.invalidate(taskDetailProvider(task.id));
      ref.invalidate(homeDataProvider);
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userMessageFor(error));
    }
  }

  bool _linkGrant(Map<String, Object?> summary, String action, Object? id) {
    return summary['founder'] == true || crmTaskLinkGrants(summary).any((grant) =>
        grant['category'] == 'task_link' && grant['action'] == action &&
        (grant['allCustomers'] == true || id == null || grant['customerId'] == id));
  }

  bool _canSetLink(Map<String, Object?> summary) {
    if (!_can('customerId')) return false;
    final original = _existing?.customerId;
    if (original != null) {
      return _customerNameReadable(summary, original) &&
          _linkGrant(summary, 'delete', original);
    }
    return _isCreate || _currentUnprojectedTask()?.canEditField('customerId') == true;
  }

  TaskRecord? _currentUnprojectedTask() {
    final existing = _existing!;
    // 权限明确收回时立即放弃缓存，避免残留过期的关联入口。
    final authority = ref.read(crmSummaryViewProvider).value;
    if (authority != null && authority['entryVisible'] != true) {
      _lastUnprojectedTask = null;
      return null;
    }
    final projection = ref.read(taskCustomerProjectionProvider(existing.id));
    // 5 秒轮询重投影期间保留上一次结果，关联客户入口不会闪没。
    final task = projection.value ?? _lastUnprojectedTask;
    if (task != null) _lastUnprojectedTask = task;
    return task?.rowVersion == existing.rowVersion ? task : null;
  }

  Future<void> _pickCustomer() async {
    final rows = <Map<String, Object?>>[];
    try {
      await for (final page in ref.read(crmApiProvider).pages('/customers')) {
        if (!mounted || !_current) return;
        rows.addAll(crmRows(page['items']));
      }
    } catch (error) {
      if (mounted && _current) setState(() => _error = userMessageFor(error));
      return;
    }
    if (!mounted || !_current) return;
    await showDialog<void>(
      context: context,
      builder: (_) => Consumer(builder: (context, ref, child) {
        final authority = ref.watch(crmSummaryViewProvider);
        // 轮询刷新期间保留上一份摘要，候选列表不会瞬间清空。
        final summary = authority.value;
        final visible = summary == null || !_current || !_canSetLink(summary)
            ? const <Map<String, Object?>>[]
            : rows.where((row) => _linkGrant(summary, 'create', row['id']) &&
                _customerNameReadable(summary, row['id'])).toList();
        return _CustomerSearchDialog(rows: visible, onSelect: _selectCustomer);
      }),
    );
  }

  bool _selectCustomer(Map<String, Object?> chosen) {
    if (!mounted || !_current) return false;
    final authority = ref.read(crmSummaryViewProvider);
    final summary = authority.asData?.value;
    if (authority.isLoading || summary == null || !_canSetLink(summary) ||
        !_linkGrant(summary, 'create', chosen['id']) ||
        !_customerNameReadable(summary, chosen['id'])) {
      return false;
    }
    setState(() {
      _customerId = crmText(chosen['id']);
      _customerName = crmText(chosen['name']);
      _customerChanged = true;
      _dirty = true;
    });
    return true;
  }

  bool _customerNameReadable(Map<String, Object?> summary, Object? id) {
    final scope = crmMap(summary['customerScope']);
    return summary['founder'] == true || scope['all'] == true ||
        (scope['customerIds'] as List? ?? const []).contains(id);
  }

  Future<void> _save() async {
    if (!_current || _saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final scheduleError = _validateSchedule();
    if (scheduleError != null) {
      setState(() => _error = scheduleError);
      return;
    }
    if (_assignees.isEmpty) {
      setState(() => _error = '至少需要一位负责人');
      return;
    }
    if (!_isCreate && !_hasFieldEdits) {
      setState(() => _error = '没有需要保存的修改');
      return;
    }
    if (!_isCreate) {
      if (_reasonController.text.trim().isEmpty) {
        setState(() => _error = '请填写修改原因');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
      _conflictHint = null;
    });
    try {
      final api = ref.read(tasksApiProvider);
      final keys = ref.read(operationKeysProvider);
      final TaskMutationResult result;
      if (_isCreate) {
        final payload = _createPayload();
        final key = keys.keyFor(
          scope: 'task:create',
          method: 'POST',
          path: '/tasks',
          body: payload,
        );
        result = await api.create(payload: payload, idempotencyKey: key);
        if (!mounted || !_current) return;
        keys.complete('task:create');
      } else if (_onlySchedule) {
        final payload = _reschedulePayload();
        final key = keys.keyFor(
          scope: 'task:reschedule:${_existing!.id}',
          method: 'PATCH',
          path: '/tasks/${_existing!.id}',
          body: payload,
        );
        result = await api.change(
          id: _existing!.id,
          command: 'reschedule',
          payload: payload,
          idempotencyKey: key,
        );
        if (!mounted || !_current) return;
        keys.complete('task:reschedule:${_existing!.id}');
      } else {
        final payload = _changePayload();
        final key = keys.keyFor(
          scope: 'task:change:${_existing!.id}',
          method: 'PATCH',
          path: '/tasks/${_existing!.id}',
          body: payload,
        );
        result = await api.change(
          id: _existing!.id,
          command: 'change',
          payload: payload,
          idempotencyKey: key,
        );
        if (!mounted || !_current) return;
        keys.complete('task:change:${_existing!.id}');
      }
      if (!_isCreate) {
        ref.read(taskTableRevisionProvider.notifier).markChanged();
      }
      ref.invalidate(taskDetailProvider(result.taskId));
      if (!mounted || !_current) return;
      setState(() => _saving = false);
      await _showOutcome(result);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted || !_current) return;
      setState(() {
        _saving = false;
        _error = error is ApiException ? userMessageFor(error) : '保存失败，请重试';
      });
      if (error is ApiException &&
          (error.isConflict || error.statusCode == 412)) {
        setState(() => _conflictHint = '任务已更新，当前修改仍保留；请确认后重新提交。');
        await _refreshVersion();
      }
    }
  }

  Future<void> _showOutcome(TaskMutationResult result) async {
    if (!mounted || !_current) return;
    final reviewer = await _resolveActualReviewer(result.requestId);
    if (!mounted || !_current) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(result.appliedDirectly ? '已直接生效' : '已提交审核'),
        content: Text(
          result.appliedDirectly
              ? '本任务按规则直接生效。'
              : '申请已提交${reviewer == null ? '' : '，审核人：$reviewer'}。',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  /// 提交后回读申请详情，展示实际保存的审核人，而不是只信预览。
  Future<String?> _resolveActualReviewer(String? requestId) async {
    if (requestId == null || requestId.isEmpty) return null;
    try {
      final request = await ref.read(approvalsApiProvider).detail(requestId);
      final reviewerId = request.currentReviewerId ?? request.route?.reviewerId;
      if (reviewerId == null) return null;
      for (final person in request.participants) {
        if (person.id == reviewerId) return person.displayName;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _refreshVersion() async {
    final id = _existing?.id;
    if (id == null) return;
    try {
      await ref.read(tasksApiProvider).detail(id);
    } catch (_) {
      // 读取失败时保留草稿与冲突提示，用户可再试。
    }
  }

  Map<String, Object?> _createPayload() {
    return {
      'title': _titleController.text.trim(),
      'description': _descriptionController.text.trim(),
      'priority': _priority,
      'allDay': _allDay,
      if (_allDay) ...{
        'startDate': _allDayStart!.iso,
        'dueDate': _allDayEnd!.iso,
      } else ...{
        'startAt': _startAt!.toUtc().toIso8601String(),
        'dueAt': _dueAt!.toUtc().toIso8601String(),
      },
      'assigneeIds': [for (final person in _assignees) person.id],
      'tagIds': _selectedTagIds,
      'parentTaskId': ?_parentTaskId,
      'customerId': ?_customerId,
    };
  }

  Map<String, Object?> _schedulePayload() {
    return {
      'allDay': _allDay,
      if (_allDay) ...{
        'startDate': _allDayStart!.iso,
        'dueDate': _allDayEnd!.iso,
      } else ...{
        'startAt': _startAt!.toUtc().toIso8601String(),
        'dueAt': _dueAt!.toUtc().toIso8601String(),
      },
    };
  }

  Map<String, Object?> _reschedulePayload() {
    return {..._schedulePayload(), 'reason': _reasonController.text.trim()};
  }

  Map<String, Object?> _changePayload() {
    final existing = _existing!;
    final payload = <String, Object?>{'reason': _reasonController.text.trim()};
    if (_can('title') && _titleController.text.trim() != existing.title) {
      payload['title'] = _titleController.text.trim();
    }
    if (_can('description') &&
        _descriptionController.text.trim() != existing.description) {
      payload['description'] = _descriptionController.text.trim();
    }
    if (_can('priority') && _priority != existing.priority) {
      payload['priority'] = _priority;
    }
    if (_can('assigneeIds') &&
        _assignees.map((p) => p.id).join(',') !=
            existing.assigneeIds.join(',')) {
      payload['assigneeIds'] = [for (final person in _assignees) person.id];
    }
    if (_can('tagIds') &&
        _selectedTagIds.join(',') != existing.tagIds.join(',')) {
      payload['tagIds'] = _selectedTagIds;
    }
    if (_parentChanged && _can('parentTaskId')) {
      payload['parentTaskId'] = _parentTaskId;
    }
    if (_customerChanged && _can('customerId')) {
      payload['customerId'] = _customerId;
    }
    if (_can('progressNote') &&
        _progressController.text.trim() != existing.progressNote) {
      payload['progressNote'] = _progressController.text.trim();
    }
    if (_scheduleChanged(existing)) {
      payload.addAll(_schedulePayload());
    }
    return payload;
  }

  Future<void> _pickDateTime({required bool isStart}) async {
    final current = isStart ? _startAt : _dueAt;
    final businessDate = ref.read(workspaceClockProvider).businessDate;
    final minimum = _isCreate
        ? DateTime(businessDate.year, businessDate.month, businessDate.day)
        : DateTime(2020, 1, 1);
    final startDate = _startAt == null ? null : _zone.dateOf(_startAt!);
    final startDay = startDate == null
        ? null
        : DateTime(startDate.year, startDate.month, startDate.day);
    final candidate = current ?? DateTime.now();
    final minimumForPick =
        !isStart && startDay != null && startDay.isAfter(minimum)
        ? startDay
        : minimum;
    final initial = candidate.isBefore(minimumForPick)
        ? minimumForPick
        : candidate;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: minimum,
      lastDate: DateTime(2040, 12, 31),
      selectableDayPredicate: isStart
          ? null
          : (day) => DatePickerBounds.endOnOrAfter(day, startDay),
      cancelText: '取消',
      confirmText: '确定',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      initialEntryMode: TimePickerEntryMode.inputOnly,
      cancelText: '取消',
      confirmText: '确定',
    );
    if (time == null || !mounted) return;
    final value = _zone.at(
      CompanyDate(date.year, date.month, date.day),
      hour: time.hour,
      minute: time.minute,
    );
    if (!isStart && _startAt != null && value.isBefore(_startAt!)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('结束时间不能早于开始时间')));
      return;
    }
    setState(() {
      if (isStart) {
        _startAt = value;
        if (_dueAt != null && _dueAt!.isBefore(value)) _dueAt = value;
      } else {
        _dueAt = value;
      }
      _dirty = true;
    });
  }

  Future<void> _pickAllDayDate({required bool isStart}) async {
    final current = isStart ? _allDayStart : _allDayEnd;
    final initial = current ?? ref.read(workspaceClockProvider).businessDate;
    final businessDate = ref.read(workspaceClockProvider).businessDate;
    final minimum = _isCreate
        ? DateTime(businessDate.year, businessDate.month, businessDate.day)
        : DateTime(2020, 1, 1);
    final startDay = isStart || _allDayStart == null
        ? null
        : DateTime(_allDayStart!.year, _allDayStart!.month, _allDayStart!.day);
    final minimumForPick =
        !isStart && startDay != null && startDay.isAfter(minimum)
        ? startDay
        : minimum;
    final initialDate = DateTime(initial.year, initial.month, initial.day);
    final selectedInitial = initialDate.isBefore(minimumForPick)
        ? minimumForPick
        : initialDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: selectedInitial,
      firstDate: minimum,
      lastDate: DateTime(2040, 12, 31),
      selectableDayPredicate: isStart
          ? null
          : (day) => DatePickerBounds.endOnOrAfter(day, startDay),
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    final date = CompanyDate(picked.year, picked.month, picked.day);
    setState(() {
      if (isStart) {
        _allDayStart = date;
        if (_allDayEnd == null || _allDayEnd!.isBefore(date)) _allDayEnd = date;
      } else {
        _allDayEnd = date;
        if (_allDayStart == null || date.isBefore(_allDayStart!)) {
          _allDayStart = date;
        }
      }
      _dirty = true;
    });
  }

  void _switchAllDay(bool value) {
    final zone = _zone;
    setState(() {
      if (value) {
        // 从定时切换到全天：结束取原截止所在日；若原截止为次日 00:00，则回退一天，避免多推进一次。
        final start =
            _startAt ??
            zone.at(ref.read(workspaceClockProvider).businessDate, hour: 9);
        final due = _dueAt ?? start;
        final startDate = CompanyDate(start.year, start.month, start.day);
        var dueDate = CompanyDate(due.year, due.month, due.day);
        if (due.hour == 0 && due.minute == 0 && dueDate.isAfter(startDate)) {
          dueDate = dueDate.addDays(-1);
        }
        _allDayStart = startDate;
        _allDayEnd = dueDate.isBefore(startDate) ? startDate : dueDate;
      } else {
        final startDate = _allDayStart ?? zone.dateOf(DateTime.now().toUtc());
        final endDate = _allDayEnd ?? startDate;
        _startAt = zone.at(startDate, hour: 9);
        _dueAt = zone.at(endDate, hour: 18);
      }
      _allDay = value;
      _dirty = true;
    });
  }

  Future<void> _pickParent() async {
    final queryController = TextEditingController();
    List<TaskRecord> results = const [];
    var loading = false;
    final selected = await showModalBottomSheet<TaskRecord?>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> search(String query) async {
              setSheetState(() => loading = true);
              try {
                final found = await ref
                    .read(tasksApiProvider)
                    .searchParentTasks(query);
                setSheetState(() {
                  results = found
                      .where((task) => task.id != _existing?.id)
                      .toList();
                  loading = false;
                });
              } catch (_) {
                setSheetState(() => loading = false);
              }
            }

            if (!loading && results.isEmpty) {
              unawaited(search(''));
            }
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: queryController,
                        decoration: const InputDecoration(
                          labelText: '按名称搜索父任务',
                          isDense: true,
                        ),
                        onSubmitted: search,
                      ),
                    ),
                    if (loading) const LinearProgressIndicator(),
                    SizedBox(
                      height: 280,
                      child: ListView.builder(
                        itemCount: results.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return ListTile(
                              leading: const Icon(Icons.clear),
                              title: const Text('不设置父任务'),
                              onTap: () => Navigator.of(context).pop(_noParent),
                            );
                          }
                          final task = results[index - 1];
                          return ListTile(
                            title: FadingNameText(task.title, maxLines: 1),
                            subtitle: Text(task.scheduleText(_zone)),
                            onTap: () => Navigator.of(context).pop(task),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    queryController.dispose();
    if (!mounted || selected == null) return;
    setState(() {
      if (identical(selected, _noParent)) {
        _parentTaskId = null;
        _parentUnavailable = false;
      } else {
        _parentTaskId = selected.id;
        _parentUnavailable = false;
      }
      _parentChanged = true;
      _dirty = true;
    });
  }

  static final TaskRecord _noParent = const TaskRecord(id: '', title: '');

  /// 新建时普通员工默认本人，三类管理者初始为空。会话身份可能在首帧后才到达，
  /// 因此在这里（而不是 initState）按当前真实角色补默认值，且只补一次。
  void _maybeApplyDefaultAssignee(EmployeeUser? user) {
    if (!_isCreate || _defaultAssigneeApplied || _loadingMeta) return;
    if (user == null) return;
    _defaultAssigneeApplied = true;
    if (!user.defaultsSelfAsAssignee || _assignees.isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _assignees.isNotEmpty) return;
      setState(() {
        _assignees = [
          PersonSummary(
            id: user.id,
            displayName: user.displayName,
            departmentName: user.departmentName,
            teamName: user.teamName,
            positionName: user.positionName,
          ),
        ];
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final existing = _existing;
    final authority = _metadataReady && (_can('customerId') || _customerId != null)
        ? ref.watch(crmSummaryViewProvider) : null;
    // 5 秒权限轮询会把摘要置为 loading；保留上一份，避免关联客户区闪没。
    final summary = authority?.value;
    final needsUnprojectedTask = summary != null && existing != null &&
        existing.customerId == null && _can('customerId') &&
        (_linkGrant(summary, 'create', null) || _linkGrant(summary, 'delete', null));
    if (needsUnprojectedTask) {
      ref.watch(taskCustomerProjectionProvider(existing.id));
    }
    final canSetLink = summary != null && _canSetLink(summary);
    final canPickLink = canSetLink && _linkGrant(summary, 'create', null);
    final canClearLink = canSetLink && (_customerId != null ||
        (!_customerChanged && needsUnprojectedTask &&
            _currentUnprojectedTask()?.canClearCustomerLink == true));
    final customerName = summary != null && _customerNameReadable(summary, _customerId) &&
        (_customerChanged || _isCreate || _linkGrant(summary, 'read', _customerId))
        ? _customerName : null;
    _maybeApplyDefaultAssignee(ref.watch(currentUserProvider));
    final title = _isCreate ? '新建任务' : (_onlySchedule ? '调整排期' : '编辑任务');
    return UnsavedChangesGuard(
      hasUnsavedChanges: _dirty && _hasFieldEdits,
      child: PandoraPage(
        title: title,
        showBack: true,
        onBack: () => Navigator.of(context).maybePop(),
        child: Form(
          key: _formKey,
          onChanged: () => setState(() => _dirty = true),
          child: _loadingMeta
              ? const LoadingView(label: '正在读取可选项')
              : ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (existing != null && _onlySchedule)
                      _InfoBanner(text: '你当前只能调整这条任务的排期；其他字段与状态保持不变。'),
                    if (_can('title'))
                      TextFormField(
                        controller: _titleController,
                        maxLength: 80,
                        decoration: const InputDecoration(labelText: '任务标题'),
                        validator: (value) =>
                            (value ?? '').trim().isEmpty ? '请输入任务标题' : null,
                      ),
                    if (_can('description'))
                      TextFormField(
                        controller: _descriptionController,
                        minLines: 3,
                        maxLines: 6,
                        maxLength: 5000,
                        decoration: const InputDecoration(
                          labelText: '任务说明',
                          alignLabelWithHint: true,
                        ),
                        validator: (value) =>
                            (value ?? '').trim().isEmpty ? '请填写任务说明' : null,
                      ),
                    if (_can('priority')) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _priority,
                        decoration: const InputDecoration(labelText: '紧急程度'),
                        items: const [
                          DropdownMenuItem(value: 'urgent', child: Text('紧急')),
                          DropdownMenuItem(value: 'high', child: Text('高')),
                          DropdownMenuItem(value: 'medium', child: Text('中')),
                          DropdownMenuItem(value: 'low', child: Text('低')),
                        ],
                        onChanged: (value) => setState(() {
                          _priority = value ?? 'medium';
                          _dirty = true;
                        }),
                      ),
                    ],
                    if (_can('allDay')) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            '排期',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const Spacer(),
                          SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(value: false, label: Text('定时')),
                              ButtonSegment(value: true, label: Text('全天')),
                            ],
                            selected: {_allDay},
                            onSelectionChanged: (selection) =>
                                _switchAllDay(selection.first),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_allDay)
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _pickAllDayDate(isStart: true),
                                child: Text('开始 ${_allDayStart?.iso ?? '未选'}'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () =>
                                    _pickAllDayDate(isStart: false),
                                child: Text('结束 ${_allDayEnd?.iso ?? '未选'}'),
                              ),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _pickDateTime(isStart: true),
                                child: Text(
                                  '开始 ${_startAt == null ? '未选' : '${_zone.formatDate(_startAt!)} ${_zone.formatTime(_startAt!)}'}',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _pickDateTime(isStart: false),
                                child: Text(
                                  '结束 ${_dueAt == null ? '未选' : '${_zone.formatDate(_dueAt!)} ${_zone.formatTime(_dueAt!)}'}',
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                    if (_can('assigneeIds')) ...[
                      const SizedBox(height: 16),
                      Text(
                        '负责人',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 4),
                      AssigneePicker(
                        dismissSearchOnTapOutside: true,
                        selected: _assignees,
                        candidates: _candidates,
                        search: (query) async {
                          try {
                            final refreshed = await ref
                                .read(tasksApiProvider)
                                .assigneeCandidates(
                                  query: query,
                                  purpose: _isCreate ? 'create' : 'edit',
                                );
                            if (mounted) {
                              setState(() => _candidates = refreshed);
                            }
                          } catch (_) {
                            // 搜索失败保留当前候选，用户可重试。
                          }
                        },
                        onChanged: (next) => setState(() {
                          _assignees = next;
                          _dirty = true;
                        }),
                      ),
                    ] else if (_assignees.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        '负责人',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      for (var index = 0; index < _assignees.length; index++)
                        Text('${index + 1}. ${_assignees[index].displayName}'),
                    ],
                    if (_can('tagIds')) ...[
                      const SizedBox(height: 16),
                      Text('标签', style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 6),
                      TagSelector(
                        selected: _selectedTags,
                        catalog: _tagCatalog,
                        onChanged: (next) => setState(() {
                          _selectedTags = next;
                          _dirty = true;
                        }),
                      ),
                      if (ref.read(currentUserProvider)?.isFounder == true)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _saving ? null : _createInlineTag,
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('新建公司标签'),
                          ),
                        ),
                    ],
                    if (canPickLink || canClearLink || customerName != null) ...[
                      const SizedBox(height: 16),
                      Text('关联客户', style: Theme.of(context).textTheme.labelLarge),
                      Row(children: [
                        Expanded(child: Text(customerName ??
                            (_isCreate || _customerChanged ? '未关联' : ''))),
                        if (canPickLink) TextButton(
                          onPressed: _saving ? null : _pickCustomer,
                          child: const Text('选择/更换')),
                        if (canClearLink)
                          TextButton(onPressed: _saving ? null : () => setState(() {
                            _customerId = null;
                            _customerName = null;
                            _customerChanged = true;
                            _dirty = true;
                          }), child: const Text('清除')),
                      ]),
                    ],
                    if (_can('parentTaskId')) ...[
                      const SizedBox(height: 16),
                      Text(
                        '父任务',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _parentTaskId == null
                                  ? '未设置'
                                  : (_parentUnavailable
                                        ? '原父任务不可见（保持不变）'
                                        : '已选择父任务'),
                              style: const TextStyle(
                                color: PandoraColors.muted,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _pickParent,
                            child: const Text('搜索/更换'),
                          ),
                          if (_parentTaskId != null)
                            TextButton(
                              onPressed: () => setState(() {
                                _parentTaskId = null;
                                _parentUnavailable = false;
                                _parentChanged = true;
                                _dirty = true;
                              }),
                              child: const Text('清除'),
                            ),
                        ],
                      ),
                    ],
                    if (_can('progressNote')) ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _progressController,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 2000,
                        decoration: const InputDecoration(
                          labelText: '进展说明（可选，首次填写后进入进行中）',
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                    if (!_isCreate) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _reasonController,
                        maxLength: 500,
                        decoration: const InputDecoration(
                          labelText: '修改原因（必填）',
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    ReviewerPreviewPanel(
                      payload: {
                        'operation': _isCreate
                            ? 'create'
                            : (_onlySchedule ? 'reschedule' : 'change'),
                        if (_existing != null) ...{
                          'taskId': _existing!.id,
                          'assigneeIds': [
                            for (final person in _assignees) person.id,
                          ],
                          if (!_onlySchedule)
                            'fields': _editableFields.toList()..sort(),
                        },
                      },
                    ),
                    if (_conflictHint != null) ...[
                      const SizedBox(height: 8),
                      _InfoBanner(text: _conflictHint!, isError: true),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: const TextStyle(color: PandoraColors.overdue),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_isCreate ? '提交任务' : '保存修改'),
                    ),
                    if (_canDeleteTask) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: PandoraColors.overdue,
                        ),
                        onPressed: _saving ? null : _deleteTask,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除任务'),
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.text, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError ? PandoraColors.overdue : PandoraColors.open;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

class _CustomerSearchDialog extends ConsumerStatefulWidget {
  const _CustomerSearchDialog({required this.rows, required this.onSelect});

  final List<Map<String, Object?>> rows;
  final bool Function(Map<String, Object?>) onSelect;

  @override
  ConsumerState<_CustomerSearchDialog> createState() => _CustomerSearchDialogState();
}

class _CustomerSearchDialogState extends ConsumerState<_CustomerSearchDialog> {
  final _search = TextEditingController();
  bool _checking = false;
  String? _error;

  Future<void> _choose(Map<String, Object?> row) async {
    if (_checking) return;
    if (ref.read(crmSummaryViewProvider).isLoading) {
      setState(() {
        _checking = true;
        _error = null;
      });
      try {
        await ref.read(crmSummaryProvider.future);
      } catch (_) {
        if (mounted) {
          setState(() {
            _checking = false;
            _error = '无法核对权限，请稍后重试';
          });
        }
        return;
      }
    }
    // A cancelled dialog may still be mounted during its exit animation.
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (widget.onSelect(row)) {
      Navigator.pop(context);
    } else {
      setState(() {
        _checking = false;
        _error = '当前无法关联该客户，请重新选择';
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final matches = widget.rows.where((row) =>
        crmText(row['name']).toLowerCase().contains(query)).toList();
    return AlertDialog(
      title: const Text('关联客户'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(children: [
          TextField(
            controller: _search,
            enabled: !_checking,
            onChanged: (_) => setState(() => _error = null),
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            decoration: InputDecoration(
              labelText: '搜索客户',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty ? null : IconButton(
                tooltip: '清空搜索',
                onPressed: () => setState(() {
                  _search.clear();
                  _error = null;
                }),
                icon: const Icon(Icons.clear),
              ),
            ),
          ),
          if (_checking) const Text('正在核对客户权限…'),
          if (_error != null) Text(_error!),
          Expanded(
            child: matches.isEmpty
                ? const Center(child: Text('没有匹配的客户'))
                : ListView.builder(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final row = matches[index];
                      return ListTile(
                        title: Text(crmText(row['name'])),
                        onTap: _checking ? null : () => _choose(row),
                      );
                    },
                  ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      ],
    );
  }
}
