import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/company/company_time.dart';
import '../../../core/company/date_picker_bounds.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/providers.dart';
import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/fading_name_text.dart';
import '../../../core/widgets/state_views.dart';
import '../../approvals/domain/approval_request.dart';
import '../domain/task_record.dart';
import 'task_providers.dart';

/// 数据区列定义：名称列固定在左侧，其余列在窄屏横向滚动区中完整可达。
enum _TableColumnId {
  relation,
  assignees,
  creator,
  createdAt,
  description,
  acceptance,
  start,
  due,
  allDay,
  executionState,
  done,
  priority,
  progress,
  pending,
  overdue,
  parent,
}

class _TableColumn {
  const _TableColumn(this.id, this.label, this.width, {this.sortKey});

  final _TableColumnId id;
  final String label;
  final double width;

  /// 六个服务端排序字段之一；null 表示该列不可排序。
  final String? sortKey;
}

class TaskTablePage extends ConsumerStatefulWidget {
  const TaskTablePage({super.key});

  @override
  ConsumerState<TaskTablePage> createState() => _TaskTablePageState();
}

class _TaskTablePageState extends ConsumerState<TaskTablePage> {
  static const int _pageSize = 50;
  static const double _titleWidth = 168;
  static const double _headerHeight = 44;
  static const double _rowHeight = 66;

  /// 按规范顺序展示全部字段：关系、负责人、来源、时间、正文、状态、待审、逾期和父任务。
  static const List<_TableColumn> _columns = [
    _TableColumn(_TableColumnId.relation, '本人关系', 96),
    _TableColumn(_TableColumnId.assignees, '负责人', 150),
    _TableColumn(_TableColumnId.creator, '原创建者', 110),
    _TableColumn(
      _TableColumnId.createdAt,
      '创建时间',
      130,
      sortKey: 'createdAt',
    ),
    _TableColumn(_TableColumnId.description, '说明', 190),
    _TableColumn(_TableColumnId.acceptance, '完成标准', 190),
    _TableColumn(_TableColumnId.start, '开始时间', 130, sortKey: 'startAt'),
    _TableColumn(_TableColumnId.due, '截止时间', 130, sortKey: 'dueAt'),
    _TableColumn(_TableColumnId.allDay, '全天', 70),
    _TableColumn(
      _TableColumnId.executionState,
      '执行状态',
      96,
      sortKey: 'state',
    ),
    _TableColumn(_TableColumnId.done, '是否完成', 76),
    _TableColumn(_TableColumnId.priority, '紧急程度', 96, sortKey: 'priority'),
    _TableColumn(_TableColumnId.progress, '进展备注', 190),
    _TableColumn(_TableColumnId.pending, '待审/冻结', 150),
    _TableColumn(_TableColumnId.overdue, '逾期', 84),
    _TableColumn(_TableColumnId.parent, '上级任务', 120),
  ];

  static double get _dataWidth =>
      _columns.fold(0, (sum, column) => sum + column.width);

  final _search = TextEditingController();
  final _headerHorizontal = ScrollController();
  final _bodyHorizontal = ScrollController();
  final _leftVertical = ScrollController();
  final _rightVertical = ScrollController();
  bool _syncingHorizontal = false;
  bool _syncingVertical = false;
  List<TaskRecord> _items = const [];
  int _total = 0;
  int _pageIndex = 0;
  String _relation = 'all';
  String _completion = 'all';
  String _appliedQuery = '';
  String _sort = 'startAt';
  String _direction = 'asc';
  DateTime? _from;
  DateTime? _to;
  AppPreferences? _preferences;
  int _requestId = 0;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _bodyHorizontal.addListener(
      () => _syncHorizontal(_bodyHorizontal, _headerHorizontal),
    );
    _headerHorizontal.addListener(
      () => _syncHorizontal(_headerHorizontal, _bodyHorizontal),
    );
    _leftVertical.addListener(
      () => _syncVertical(_leftVertical, _rightVertical),
    );
    _rightVertical.addListener(
      () => _syncVertical(_rightVertical, _leftVertical),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_restore()));
  }

  @override
  void dispose() {
    _search.dispose();
    _headerHorizontal.dispose();
    _bodyHorizontal.dispose();
    _leftVertical.dispose();
    _rightVertical.dispose();
    super.dispose();
  }

  /// 表头与数据区共用同一横向偏移；任一方向拖动都会带动另一侧。
  void _syncHorizontal(ScrollController source, ScrollController target) {
    if (_syncingHorizontal || !source.hasClients || !target.hasClients) {
      return;
    }
    final max = target.position.maxScrollExtent;
    final next = source.offset.clamp(0.0, max);
    if ((target.offset - next).abs() < .5) return;
    _syncingHorizontal = true;
    target.jumpTo(next);
    _syncingHorizontal = false;
  }

  /// 固定名称列与数据区行高一致，纵向滚动保持同步。
  void _syncVertical(ScrollController source, ScrollController target) {
    if (_syncingVertical || !source.hasClients || !target.hasClients) return;
    final max = target.position.maxScrollExtent;
    final next = source.offset.clamp(0.0, max);
    if ((target.offset - next).abs() < .5) return;
    _syncingVertical = true;
    target.jumpTo(next);
    _syncingVertical = false;
  }

  Future<void> _restore() async {
    String? accountId;
    for (var attempt = 0; attempt < 5 && accountId == null; attempt++) {
      accountId = ref.read(currentUserProvider)?.id;
      if (accountId == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
    _preferences = await AppPreferences.load(accountId);
    final rawFilters = _preferences?.getString('tasksTable.filters');
    if (rawFilters != null && rawFilters.isNotEmpty) {
      try {
        final json = Map<String, Object?>.from(jsonDecode(rawFilters) as Map);
        _relation = json['relation']?.toString() ?? _relation;
        _completion = json['completion']?.toString() ?? _completion;
        _sort = json['sort']?.toString() ?? _sort;
        _direction = json['direction']?.toString() ?? _direction;
        _appliedQuery = json['q']?.toString() ?? '';
        _search.text = _appliedQuery;
        _from = DateTime.tryParse(json['from']?.toString() ?? '');
        _to = DateTime.tryParse(json['to']?.toString() ?? '');
      } catch (_) {
        // 损坏偏好安全回退默认值，不影响请求。
      }
    }
    _pageIndex =
        int.tryParse(_preferences?.getString('tasksTable.pageIndex') ?? '') ??
        0;
    if (!mounted) return;
    await _loadPage(_pageIndex);
  }

  Future<void> _loadPage(int page) async {
    final requestId = ++_requestId;
    final api = ref.read(tasksApiProvider);
    final relation = _relation;
    final completion = _completion;
    final query = _appliedQuery;
    final sort = _sort;
    final direction = _direction;
    final from = _dateIso(_from);
    final to = _dateIso(_to);
    var targetPage = page.clamp(0, 1 << 30);
    setState(() {
      _loading = true;
      _error = null;
      _pageIndex = targetPage;
    });
    try {
      while (true) {
        final result = await api.table(
          relation: relation,
          completion: completion,
          query: query,
          sort: sort,
          direction: direction,
          from: from,
          to: to,
          limit: _pageSize,
          offset: targetPage * _pageSize,
        );
        if (!mounted || requestId != _requestId) return;
        final lastPage = result.total > 0 ? (result.total - 1) ~/ _pageSize : 0;
        if (targetPage > lastPage) {
          targetPage = lastPage;
          continue;
        }
        setState(() {
          _pageIndex = targetPage;
          _items = result.items;
          _total = result.total;
          _loading = false;
        });
        unawaited(_saveString('tasksTable.pageIndex', '$_pageIndex'));
        return;
      }
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _saveString(String key, String value) async {
    await _preferences?.setString(key, value);
  }

  Future<void> _persistFilters() async {
    await _saveString(
      'tasksTable.filters',
      jsonEncode({
        'relation': _relation,
        'completion': _completion,
        'q': _appliedQuery,
        'sort': _sort,
        'direction': _direction,
        'from': _dateIso(_from),
        'to': _dateIso(_to),
      }),
    );
  }

  Future<void> _applyFilter(VoidCallback change) async {
    setState(() {
      change();
      _appliedQuery = _search.text;
      _pageIndex = 0;
    });
    await _persistFilters();
    await _loadPage(0);
  }

  /// 列头排序：新列先升序，同列在升/降之间切换，并回到第一页。
  void _sortBy(String key) {
    final nextDirection = _sort == key && _direction == 'asc' ? 'desc' : 'asc';
    unawaited(
      _applyFilter(() {
        _sort = key;
        _direction = nextDirection;
      }),
    );
  }

  String? _dateIso(DateTime? value) => value == null
      ? null
      : '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    ref.watch(accountEpochProvider);
    return PandoraPage(
      title: '任务表单',
      showBack: true,
      child: Column(
        children: [
          _filters(),
          const Divider(height: 1),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _filters() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _applyFilter(() {}),
                decoration: InputDecoration(
                  hintText: '搜索任务名称',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: '清空搜索',
                    onPressed: () {
                      _search.clear();
                      unawaited(_applyFilter(() {}));
                    },
                    icon: const Icon(Icons.clear),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _showFilters,
              icon: const Icon(Icons.filter_alt_outlined),
              label: const Text('筛选'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '共 $_total 项 · 每页 $_pageSize',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );

  Future<void> _showFilters() async {
    var relation = _relation;
    var completion = _completion;
    var sort = _sort;
    var direction = _direction;
    var from = _from;
    var to = _to;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('筛选', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: relation,
                    decoration: const InputDecoration(labelText: '关系'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('全部')),
                      DropdownMenuItem(value: 'assigned', child: Text('我负责')),
                      DropdownMenuItem(value: 'created', child: Text('我创建')),
                      DropdownMenuItem(value: 'managed', child: Text('我管理')),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => relation = value ?? relation),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: completion,
                    decoration: const InputDecoration(labelText: '完成状态'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('全部')),
                      DropdownMenuItem(value: 'unfinished', child: Text('未完成')),
                      DropdownMenuItem(value: 'completed', child: Text('已完成')),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => completion = value ?? completion),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: sort,
                          decoration: const InputDecoration(labelText: '排序字段'),
                          items: const [
                            DropdownMenuItem(
                              value: 'startAt',
                              child: Text('开始时间'),
                            ),
                            DropdownMenuItem(value: 'title', child: Text('名称')),
                            DropdownMenuItem(
                              value: 'createdAt',
                              child: Text('创建时间'),
                            ),
                            DropdownMenuItem(
                              value: 'dueAt',
                              child: Text('截止时间'),
                            ),
                            DropdownMenuItem(
                              value: 'priority',
                              child: Text('紧急程度'),
                            ),
                            DropdownMenuItem(
                              value: 'state',
                              child: Text('执行状态'),
                            ),
                          ],
                          onChanged: (value) =>
                              setSheetState(() => sort = value ?? sort),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: direction,
                          decoration: const InputDecoration(labelText: '排序方向'),
                          items: const [
                            DropdownMenuItem(value: 'asc', child: Text('升序')),
                            DropdownMenuItem(value: 'desc', child: Text('降序')),
                          ],
                          onChanged: (value) => setSheetState(
                            () => direction = value ?? direction,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await _pickFilterDate(from);
                            if (picked != null) {
                              setSheetState(() => from = picked);
                            }
                          },
                          child: Text(
                            from == null ? '日期从：不限' : '从 ${_dateIso(from)}',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await _pickFilterDate(to, start: from);
                            if (picked != null) {
                              setSheetState(() => to = picked);
                            }
                          },
                          child: Text(
                            to == null ? '日期至：不限' : '至 ${_dateIso(to)}',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setSheetState(() {
                          relation = 'all';
                          completion = 'all';
                          sort = 'startAt';
                          direction = 'asc';
                          from = null;
                          to = null;
                        }),
                        child: const Text('清空筛选'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed:
                            from != null && to != null && to!.isBefore(from!)
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                unawaited(
                                  _applyFilter(() {
                                    _relation = relation;
                                    _completion = completion;
                                    _sort = sort;
                                    _direction = direction;
                                    _from = from;
                                    _to = to;
                                  }),
                                );
                              },
                        child: const Text('应用筛选'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<DateTime?> _pickFilterDate(DateTime? current, {DateTime? start}) => showDatePicker(
    context: context,
    initialDate: DatePickerBounds.clampInitial(current ?? DateTime.now(), start)!,
    firstDate: DateTime(2020),
    lastDate: DateTime(2040, 12, 31),
    selectableDayPredicate: start == null ? null : (day) => DatePickerBounds.endOnOrAfter(day, start),
  );

  Widget _body() {
    if (_error != null && _items.isEmpty) {
      return ErrorView(error: _error!, onRetry: () => _loadPage(_pageIndex));
    }
    if (_items.isEmpty) {
      return _loading
          ? const LoadingView()
          : const EmptyView(message: '没有符合条件的任务');
    }
    final meId = ref.watch(currentUserProvider)?.id;
    final zone = ref.read(companyTimeZoneProvider);
    final now = ref.read(workspaceClockProvider).now().toUtc();
    return Column(
      children: [
        _header(),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: _titleWidth,
                child: ListView.builder(
                  key: const ValueKey('task-table-left-list'),
                  controller: _leftVertical,
                  itemExtent: _rowHeight,
                  itemCount: _items.length,
                  itemBuilder: (context, index) =>
                      _nameCell(_items[index], index),
                ),
              ),
              Expanded(
                // 视口大小的容器承载纵向数据列表：整行可垂直拖动，表头固定在上方。
                child: SizedBox(
                  key: const ValueKey('task-table-list'),
                  child: SingleChildScrollView(
                    key: const ValueKey('task-table-body-scroll'),
                    controller: _bodyHorizontal,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: _dataWidth,
                      child: ListView.builder(
                        key: const ValueKey('task-table-right-list'),
                        controller: _rightVertical,
                        itemExtent: _rowHeight,
                        itemCount: _items.length,
                        itemBuilder: (context, index) => _dataRow(
                          _items[index],
                          index,
                          meId,
                          zone,
                          now,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _pagination(),
      ],
    );
  }

  Widget _header() => SizedBox(
    height: _headerHeight,
    child: Row(
      children: [
        Container(
          width: _titleWidth,
          color: PandoraColors.petal.withValues(alpha: .35),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              const Text(
                '任务',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 6),
              Expanded(child: _sortHeader('名称', 'title')),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('task-table-header-scroll'),
            controller: _headerHorizontal,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: _dataWidth,
              child: Row(
                children: [
                  for (final column in _columns) _columnHeader(column),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _columnHeader(_TableColumn column) => Container(
    width: column.width,
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    color: PandoraColors.petal.withValues(alpha: .35),
    child: column.sortKey == null
        ? Text(
            column.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          )
        : _sortHeader(column.label, column.sortKey!),
  );

  /// 可排序列头：活动列显示方向箭头，点击切换升降序。
  Widget _sortHeader(String label, String key) {
    final active = _sort == key;
    return Semantics(
      button: true,
      label: '按$label排序',
      child: InkWell(
        onTap: () => _sortBy(key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: active ? PandoraColors.brand : null,
                  ),
                ),
              ),
              if (active) ...[
                const SizedBox(width: 2),
                Text(
                  _direction == 'asc' ? '▲' : '▼',
                  style: const TextStyle(
                    fontSize: 10,
                    color: PandoraColors.brand,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _nameCell(TaskRecord task, int index) => Material(
    key: ValueKey('task-table-row-${task.id}'),
    color: _rowColor(task, index),
    child: InkWell(
      onTap: () => _openTask(task.id),
      child: SizedBox(
        height: _rowHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: [
              if (task.tablePinned)
                const Icon(
                  Icons.push_pin,
                  size: 15,
                  color: PandoraColors.brand,
                ),
              if (task.tablePinned) const SizedBox(width: 2),
              Expanded(
                child: FadingNameText(task.title, maxLines: 2),
              ),
              IconButton(
                tooltip: task.tablePinned ? '取消表单置顶' : '置顶到表单',
                visualDensity: VisualDensity.compact,
                onPressed: task.canTablePin
                    ? () => _toggleTablePin(task)
                    : null,
                icon: Icon(
                  task.tablePinned ? Icons.push_pin : Icons.push_pin_outlined,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _dataRow(
    TaskRecord task,
    int index,
    String? meId,
    CompanyTimeZone zone,
    DateTime now,
  ) {
    final nameOf = _nameLookup(task);
    final assignees = task.assigneeIds.isEmpty
        ? '—'
        : task.assigneeIds.map(nameOf).join('、');
    return Material(
      color: _rowColor(task, index),
      child: InkWell(
        onTap: () => _openTask(task.id),
        child: SizedBox(
          height: _rowHeight,
          child: Row(
            children: [
              for (final column in _columns)
                _dataCell(
                  column,
                  task,
                  meId,
                  zone,
                  now,
                  nameOf: nameOf,
                  assignees: assignees,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 姓名只来自参与者投影；缺失时使用中文占位，绝不显示原始 id。
  String Function(String?) _nameLookup(TaskRecord task) {
    final byId = <String, String>{
      for (final person in task.participants)
        if (person.id.isNotEmpty && person.displayName.isNotEmpty)
          person.id: person.displayName,
    };
    return (id) {
      if (id == null || id.isEmpty) return '未知人员';
      final name = byId[id];
      return name == null || name.isEmpty ? '未知人员' : name;
    };
  }

  Widget _dataCell(
    _TableColumn column,
    TaskRecord task,
    String? meId,
    CompanyTimeZone zone,
    DateTime now, {
    required String Function(String?) nameOf,
    required String assignees,
  }) {
    final overdue = _isOverdue(task, zone, now);
    final (value, color) = switch (column.id) {
      _TableColumnId.relation => (_relationLabels(task, meId).join('、'), null),
      _TableColumnId.assignees => (assignees, null),
      _TableColumnId.creator => (
        task.originalCreatorId == null
            ? '—'
            : nameOf(task.originalCreatorId),
        null,
      ),
      _TableColumnId.createdAt => (
        task.createdAt == null ? '—' : zone.formatDateTime(task.createdAt!),
        null,
      ),
      _TableColumnId.description => (task.description, null),
      _TableColumnId.acceptance => (task.acceptanceCriteria, null),
      _TableColumnId.start => (_startText(task, zone), null),
      _TableColumnId.due => (task.deadlineText(zone), null),
      _TableColumnId.allDay => (task.allDay ? '是' : '否', null),
      _TableColumnId.executionState => (_executionStateLabel(task), null),
      _TableColumnId.done => (task.done ? '是' : '否', null),
      _TableColumnId.priority => (_priorityLabel(task.priority), null),
      _TableColumnId.progress => (task.progressNote, null),
      _TableColumnId.pending => (_pendingLabel(task), null),
      _TableColumnId.overdue => (
        overdue ? '已逾期' : '—',
        overdue ? PandoraColors.overdue : null,
      ),
      _TableColumnId.parent => (_parentLabel(task), null),
    };
    return SizedBox(
      width: column.width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            value.isEmpty ? '—' : value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color),
          ),
        ),
      ),
    );
  }

  Color _rowColor(TaskRecord task, int index) => task.tablePinned
      ? const Color(0xFFE8F1FC)
      : index.isEven
      ? PandoraColors.paper
      : const Color(0xFFF7F2F6);

  Widget _pagination() {
    final pages = _total == 0 ? 1 : ((_total - 1) ~/ _pageSize) + 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Row(
        children: [
          Text(
            '第 ${_pageIndex + 1} / $pages 页',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const Spacer(),
          TextButton(
            onPressed: _loading || _pageIndex <= 0
                ? null
                : () => _loadPage(_pageIndex - 1),
            child: const Text('上一页'),
          ),
          TextButton(
            onPressed: _loading || _pageIndex + 1 >= pages
                ? null
                : () => _loadPage(_pageIndex + 1),
            child: const Text('下一页'),
          ),
        ],
      ),
    );
  }

  Future<void> _openTask(String id) async {
    final epoch = ref.read(accountEpochProvider);
    final revision = ref.read(taskTableRevisionProvider);
    final changed = await context.push<bool>('/tasks/$id');
    if (!mounted || epoch != ref.read(accountEpochProvider)) return;
    if (changed == true || revision != ref.read(taskTableRevisionProvider)) {
      await _loadPage(_pageIndex);
    }
  }

  Future<void> _toggleTablePin(TaskRecord task) async {
    final keys = ref.read(operationKeysProvider);
    final pinned = !task.tablePinned;
    final scope = 'table-pin:${task.id}';
    final key = keys.keyFor(
      scope: scope,
      method: pinned ? 'PUT' : 'DELETE',
      path: '/tasks/${task.id}/table-pin',
      body: const {},
    );
    try {
      await ref
          .read(tasksApiProvider)
          .setTablePin(taskId: task.id, pinned: pinned, idempotencyKey: key);
      keys.complete(scope);
      if (mounted) await _loadPage(0);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessageFor(error))));
    }
  }

  List<String> _relationLabels(TaskRecord task, String? meId) {
    if (meId == null) return const [];
    // Creation, effective assignment and current management are independent labels; the server
    // already de-duplicated the row, so one row can legitimately show more than one relation.
    return [
      if (task.assigneeIds.contains(meId)) '负责',
      if (task.originalCreatorId == meId) '创建',
      if (task.businessOwnerId == meId) '管理',
    ];
  }

  /// 有效开始：全天只显示存储日期，不补造时刻；定时按公司时区显示。
  String _startText(TaskRecord task, CompanyTimeZone zone) {
    if (task.allDay) {
      final start = task.allDayStart;
      return start == null ? '未设置' : start.iso;
    }
    final start = task.startAt;
    return start == null ? '未设置' : zone.formatDateTime(start);
  }

  String _executionStateLabel(TaskRecord task) => switch (task.executionState) {
    'todo' => '待办',
    'doing' => '进行中',
    'done' => '已完成',
    _ => task.executionState.isEmpty ? '待办' : task.executionState,
  };

  String _priorityLabel(String value) => switch (value) {
    'urgent' => '紧急',
    'high' => '高',
    'medium' => '中',
    'low' => '低',
    _ => value.isEmpty ? '—' : value,
  };

  /// 待审列：已知申请类型显示业务文案，冻结追加标记，未知类型回退「待审」。
  String _pendingLabel(TaskRecord task) {
    if (!task.pending) return '—';
    final kind = task.pendingKind;
    final label = kind == null || kind.isEmpty
        ? '待审'
        : ApprovalRequest.kindLabels[kind] ?? '待审';
    return task.frozen ? '$label（冻结）' : label;
  }

  /// 逾期只看有效截止：全天按结束日结束时刻，定时按 dueAt；已完成不标逾期。
  bool _isOverdue(TaskRecord task, CompanyTimeZone zone, DateTime now) {
    if (task.done) return false;
    if (task.allDay) {
      final end = task.allDayEnd;
      if (end == null) return false;
      return zone.nextDayStart(end).isBefore(now);
    }
    final due = task.dueAt;
    return due != null && due.isBefore(now);
  }

  /// 无权父任务不泄露标识；有权时服务端只发标识，直接作为可读引用。
  String _parentLabel(TaskRecord task) {
    final parentId = task.parentTaskId;
    if (parentId == null || parentId.isEmpty) return '—';
    if (task.parentUnavailable) return '无权查看';
    return parentId;
  }
}
