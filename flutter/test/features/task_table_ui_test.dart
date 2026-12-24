import 'dart:async';
import 'dart:convert';

import 'package:pandora_employee/core/providers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pandora_employee/core/preferences/app_preferences.dart';
import 'package:pandora_employee/core/theme/pandora_theme.dart';
import 'package:pandora_employee/features/tasks/presentation/task_detail_page.dart';
import 'package:pandora_employee/features/tasks/presentation/task_form_page.dart';
import 'package:pandora_employee/features/tasks/presentation/task_table_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_harness.dart';

Map<String, Object?> tableTask(int index, {bool canPin = true}) => {
  'id': 't$index',
  'taskId': 't$index',
  'title': '任务 ${index.toString().padLeft(3, '0')}',
  'description': '说明 $index',
  'acceptanceCriteria': index.isEven ? '' : '历史标准 $index',
  'priority': index % 2 == 0 ? 'urgent' : 'medium',
  'allDay': false,
  'startAt': '2026-11-10T02:00:00Z',
  'dueAt': '2026-11-11T10:00:00Z',
  'executionState': index % 3 == 0 ? 'done' : 'todo',
  'status': 'applied',
  'assigneeIds': ['u1'],
  'rowVersion': 1,
  'published': true,
  'pending': false,
  'frozen': false,
  'canReschedule': true,
  'canPin': true,
  'canTablePin': canPin,
  'tablePinned': false,
  'pinned': false,
  'editableFields': ['title'],
  'originalCreatorId': 'u1',
  'createdAt': '2026-11-01T02:00:00Z',
  'executionRound': 1,
  'progressNote': index % 4 == 0 ? '进展 $index' : '',
  'parentTaskId': index == 2 ? 'parent-1' : null,
  if (index == 2) 'parentTaskTitle': '跨页父任务',
  'tags': [
    {'id': 'tag1', 'name': '标签一'},
  ],
  'participants': [
    {'id': 'u1', 'displayName': '亚里士多德'},
  ],
};

FakeBackend tableBackend({int total = 120, bool canPin = true}) {
  final backend = FakeBackend();
  backend.on('GET', '/tasks/table', (request) async {
    final offset = int.tryParse(request.query['offset']?.toString() ?? '') ?? 0;
    final limit = int.tryParse(request.query['limit']?.toString() ?? '') ?? 50;
    final end = (offset + limit).clamp(0, total);
    return FakeResponse({
      'items': [
        for (var index = offset; index < end; index++)
          tableTask(index, canPin: canPin),
      ],
      'total': total,
      'limit': limit,
      'offset': offset,
      'nextOffset': end < total ? end : null,
    });
  });
  backend.onPattern(
    'PATCH',
    RegExp(r'^/tasks/[^/]+/table-pin$'),
    (request) async => FakeResponse({'ok': true}),
  );
  backend.onPattern(
    'PUT',
    RegExp(r'^/tasks/[^/]+/table-pin$'),
    (request) async => FakeResponse({'ok': true}),
  );
  backend.onPattern(
    'DELETE',
    RegExp(r'^/tasks/[^/]+/table-pin$'),
    (request) async => FakeResponse({'ok': true}),
  );
  return backend;
}

Future<void> pumpTable(WidgetTester tester, FakeBackend backend) async {
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = buildTestContainer(backend: backend, user: employeeUser());
  addTearDown(container.dispose);
  await tester.pumpWidget(wrapWithScope(container, const TaskTablePage()));
  await tester.pumpAndSettle();
}

Future<void> pumpRoutedTable(WidgetTester tester, FakeBackend backend) async {
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = buildTestContainer(backend: backend, user: employeeUser());
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/tasks/table',
    routes: [
      GoRoute(
        path: '/tasks/table',
        builder: (context, state) => const TaskTablePage(),
      ),
      GoRoute(
        path: '/tasks/:id',
        builder: (context, state) =>
            TaskDetailPage(taskId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/tasks/:id/edit',
        builder: (context, state) =>
            TaskEditPage(taskId: state.pathParameters['id']!),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: PandoraTheme.build(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('断网重试、账号切换和撤权不会恢复旧详情或版本', (tester) async {
    final backend=tableBackend();
    var epoch=1;
    final container=buildTestContainer(backend:backend,user:employeeUser(),accountEpoch:()=>epoch);
    addTearDown(container.dispose);
    final delayed=Completer<FakeResponse>();
    backend.on('GET','/tasks/t0',(_)=>delayed.future);
    backend.on('GET','/tasks/t0/comments',(_)=>FakeResponse({'items':[]}));
    await tester.pumpWidget(wrapWithScope(container,const TaskDetailPage(taskId:'t0')));
    await tester.pump();
    backend.on('GET','/tasks/t0',(_)=>FakeResponse({},status:503));
    epoch++;
    container.invalidate(accountEpochProvider);
    await tester.pumpAndSettle();
    expect(find.text('重试'),findsOneWidget);
    backend.on('GET','/tasks/t0',(_)=>FakeResponse({...tableTask(0),'title':'最新任务'},etag:'"2"'));
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    delayed.complete(FakeResponse({...tableTask(0),'pending':true},etag:'"1"'));
    await tester.pumpAndSettle();
    expect(find.text('最新任务'),findsOneWidget);
    expect(container.read(apiClientProvider).versions['task:t0'],'"2"');
    backend.on('GET','/tasks/t0',(_)=>FakeResponse({},status:403));
    await tester.tap(find.byTooltip('刷新任务'));
    await tester.pumpAndSettle();
    expect(find.text('最新任务'),findsNothing);
    expect(find.text('删除任务'),findsNothing);
  });

  for (final approved in [true, false]) {
    testWidgets('外部裁决后重进详情 approved=$approved', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final backend = tableBackend(total: 1);
      var pending = true;
      backend.on('GET', '/tasks/t0', (_) => FakeResponse({
        ...tableTask(0),
        'title': !pending && approved ? '新标题' : '原标题',
        'pending': pending,
        'frozen': pending,
      }));
      backend.on('GET', '/tasks/t0/comments', (_) => FakeResponse({'items': []}));
      await pumpRoutedTable(tester, backend);
      Future<void> enter() async {
        await tester.tap(find.byKey(const ValueKey('task-table-row-t0')));
        await tester.pumpAndSettle();
      }
      await enter();
      expect(find.text('待审核'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      pending = false;
      await enter();
      expect(find.text('待审核'), findsNothing);
      expect(find.text(approved ? '新标题' : '原标题'), findsOneWidget);
      expect(backend.requestsFor('GET', '/tasks/t0'), hasLength(2));
    });
  }

  testWidgets('任务表单 50 条分页、页码稳定且后页置顶回第一组', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = tableBackend();
    await pumpTable(tester, backend);

    expect(find.text('共 120 项 · 每页 50'), findsOneWidget);
    expect(find.text('第 1 / 3 页'), findsOneWidget);
    expect(find.text('任务 000'), findsOneWidget);
    expect(find.text('任务 050'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, '下一页'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 页'), findsOneWidget);
    expect(find.text('任务 050'), findsOneWidget);
    expect(backend.requestsFor('GET', '/tasks/table').last.query['offset'], 50);

    await tester.tap(find.byTooltip('置顶到表单').hitTestable().first);
    await tester.pumpAndSettle();
    expect(backend.requestsFor('PUT', '/tasks/t50/table-pin'), hasLength(1));
    expect(backend.requestsFor('GET', '/tasks/table').last.query['offset'], 0);
    expect(find.text('第 1 / 3 页'), findsOneWidget);
    expect(find.text('任务 050'), findsNothing);
    expect(
      backend.requestsFor('GET', '/tasks'),
      isEmpty,
      reason: '表单置顶不得刷新或覆盖日历任务缓存',
    );
  });

  testWidgets('筛选集中在单一按钮，表头覆盖全部规定字段且无被禁文案', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = tableBackend(total: 3);
    await pumpTable(tester, backend);

    expect(find.text('任务'), findsOneWidget);
    expect(find.text('名称'), findsOneWidget);
    expect(find.text('本人关系'), findsOneWidget);
    expect(find.text('负责人'), findsOneWidget);
    expect(find.text('原创建者'), findsOneWidget);
    expect(find.text('创建时间'), findsOneWidget);
    expect(find.text('说明'), findsOneWidget);
    expect(find.text('完成标准'), findsNothing);
    expect(find.text('开始时间'), findsOneWidget);
    expect(find.text('截止时间'), findsOneWidget);
    expect(find.text('全天'), findsNothing);
    expect(find.text('执行状态'), findsOneWidget);
    expect(find.text('是否完成'), findsOneWidget);
    expect(find.text('紧急程度'), findsOneWidget);
    expect(find.text('进展备注'), findsOneWidget);
    expect(find.text('待审/冻结'), findsOneWidget);
    expect(find.text('逾期'), findsOneWidget);
    expect(find.text('上级任务'), findsOneWidget);
    expect(find.text('筛选'), findsOneWidget);
    expect(find.text('当前授权正常任务'), findsNothing);
    expect(
      find.text('任务名称固定在左侧，列头可排序；点击任务名称打开原任务详情。'),
      findsNothing,
    );

    await tester.tap(find.widgetWithText(FilledButton, '筛选'));
    await tester.pumpAndSettle();
    expect(find.text('关系'), findsOneWidget);
    expect(find.text('完成状态'), findsOneWidget);
    expect(find.text('日期从：不限'), findsOneWidget);
    expect(find.text('应用筛选'), findsOneWidget);
  });

  testWidgets('整行作为一个整体纵向滑动，表头保持固定且名称列同步', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = tableBackend(total: 20);
    await pumpTable(tester, backend);

    final left = tester.widget<ListView>(
      find.byKey(const ValueKey('task-table-left-list')),
    );
    final right = tester.widget<ListView>(
      find.byKey(const ValueKey('task-table-right-list')),
    );
    expect(left.controller!.offset, 0);

    final headerBefore = tester.getTopLeft(find.text('任务'));
    await tester.drag(
      find.byKey(const ValueKey('task-table-list')),
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
    final headerScrolled = tester.getTopLeft(find.text('任务'));
    expect(headerScrolled.dy, headerBefore.dy);
    expect(find.text('任务'), findsOneWidget);
    expect(left.controller!.offset, greaterThan(0));
    expect(right.controller!.offset, left.controller!.offset);
  });

  testWidgets('筛选、列组和页码从账号偏好恢复，不继承日历日期', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPreferences.load('u1');
    await prefs.setString(
      'tasksTable.filters',
      jsonEncode({
        'relation': 'assigned',
        'completion': 'unfinished',
        'q': '缓存',
        'sort': 'title',
        'direction': 'desc',
        'from': null,
        'to': null,
      }),
    );
    await prefs.setString('tasksTable.columnGroup', 'all');
    await prefs.setString('tasksTable.pageIndex', '1');
    final backend = tableBackend();
    await pumpTable(tester, backend);

    final request = backend.requestsFor('GET', '/tasks/table').last;
    expect(request.query['relation'], 'assigned');
    expect(request.query['completion'], 'unfinished');
    expect(request.query['q'], '缓存');
    expect(request.query['sort'], 'title');
    expect(request.query['direction'], 'desc');
    expect(request.query['from'], isNull);
    expect(request.query['offset'], 50);
    expect(find.text('第 2 / 3 页'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '筛选'), findsOneWidget);
    expect(find.text('▼'), findsOneWidget, reason: '恢复的降序排序显示活动箭头');
  });

  testWidgets('无表单置顶权限的任务不显示可写按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = tableBackend(total: 1, canPin: false);
    await pumpTable(tester, backend);

    expect(find.byTooltip('置顶到表单'), findsOneWidget);
    final pin = tester.widget<IconButton>(
      find
          .ancestor(
            of: find.byTooltip('置顶到表单').first,
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(pin.onPressed, isNull);
    expect(
      backend.requests.where(
        (request) => request.method == 'PUT' || request.method == 'PATCH',
      ),
      isEmpty,
    );
  });

  testWidgets('关系列分别标记负责、创建和管理，不把仅管理显示为无关系', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = FakeBackend();
    backend.on('GET', '/tasks/table', (_) => FakeResponse({
      'items': [
        {...tableTask(0), 'businessOwnerId': 'u1'},
        {
          ...tableTask(1),
          'title': '仅管理任务',
          'assigneeIds': ['u2'],
          'originalCreatorId': 'u2',
          'businessOwnerId': 'u1',
          'participants': [
            {'id': 'u2', 'displayName': '柏拉图'},
            {'id': 'u1', 'displayName': '亚里士多德'},
          ],
        },
      ],
      'total': 2,
      'limit': 50,
      'offset': 0,
      'nextOffset': null,
    }));
    await pumpTable(tester, backend);

    expect(find.text('本人关系'), findsOneWidget);
    expect(find.text('负责、创建、管理'), findsOneWidget);
    expect(find.text('管理'), findsOneWidget, reason: '仅管理任务仍有明确关系');
    expect(find.text('仅管理任务'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    expect(find.text('我管理'), findsOneWidget);
    await tester.tap(find.text('我管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
  });

  testWidgets('恢复我管理筛选时以 managed 请求完整结果', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPreferences.load('u1');
    await prefs.setString(
      'tasksTable.filters',
      jsonEncode({'relation': 'managed', 'completion': 'all'}),
    );
    final backend = FakeBackend();
    backend.on('GET', '/tasks/table', (_) => FakeResponse({
      'items': [
        {
          ...tableTask(1),
          'title': '仅管理任务',
          'assigneeIds': ['u2'],
          'originalCreatorId': 'u2',
          'businessOwnerId': 'u1',
        },
      ],
      'total': 1,
      'limit': 50,
      'offset': 0,
      'nextOffset': null,
    }));
    await pumpTable(tester, backend);

    expect(backend.requestsFor('GET', '/tasks/table').last.query['relation'], 'managed');
    expect(find.text('仅管理任务'), findsOneWidget);
    expect(find.text('管理'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('负责人列按 assigneeIds 原序显示姓名，不混入管理人和创建人', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = FakeBackend();
    backend.on('GET', '/tasks/table', (_) => FakeResponse({
      'items': [
        {
          ...tableTask(0),
          'title': '多负责人任务',
          'assigneeIds': ['u2', 'u1'],
          'originalCreatorId': 'u3',
          'businessOwnerId': 'u3',
          'participants': [
            {'id': 'u3', 'displayName': '苏格拉底'},
            {'id': 'u1', 'displayName': '亚里士多德'},
            {'id': 'u2', 'displayName': '柏拉图'},
          ],
        },
      ],
      'total': 1,
      'limit': 50,
      'offset': 0,
      'nextOffset': null,
    }));
    await pumpTable(tester, backend);

    expect(find.text('负责人'), findsOneWidget);
    expect(
      find.text('柏拉图、亚里士多德'),
      findsOneWidget,
      reason: '按有效 assigneeIds 的存储顺序显示，而不是参与者摘要顺序',
    );
    expect(find.textContaining('柏拉图、亚里士多德、'), findsNothing);
    expect(
      find.text('苏格拉底'),
      findsOneWidget,
      reason: '管理人/创建人只出现在原创建者列，不在负责人列',
    );
    expect(find.text('未知人员'), findsNothing);
  });

  testWidgets('窄屏固定名称列、横向滚动、列头排序与待审/全天/逾期/父任务标记', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = FakeBackend();
    backend.on('GET', '/tasks/table', (request) async {
      final offset =
          int.tryParse(request.query['offset']?.toString() ?? '') ?? 0;
      return FakeResponse({
        'items': [
          {
            ...tableTask(0),
            'title': '窄屏任务',
            'executionState': 'todo',
          },
          {
            ...tableTask(1),
            'title': '待审任务',
            'pending': true,
            'frozen': true,
            'pendingKind': 'change',
            'pendingRequestId': 'r-pending',
            'executionState': 'todo',
            'dueAt': '2026-11-20T10:00:00Z',
          },
          {
            ...tableTask(2),
            'title': '全天任务',
            'allDay': true,
            'startAt': null,
            'dueAt': null,
            'startDate': '2026-12-24',
            'dueDate': '2026-12-26',
            'executionState': 'todo',
          },
          {
            ...tableTask(3),
            'title': '逾期任务',
            'dueAt': '2026-11-01T10:00:00Z',
            'executionState': 'doing',
          },
          {
            ...tableTask(4),
            'title': '受限父任务',
            'parentTaskId': null,
            'parentTaskTitle': 'secret-parent',
            'parentUnavailable': true,
            'executionState': 'todo',
          },
          {
            ...tableTask(5),
            'title': '完成任务',
            'executionState': 'done',
            'dueAt': '2026-11-01T10:00:00Z',
          },
        ],
        'total': 120,
        'limit': 50,
        'offset': offset,
        'nextOffset': offset + 50 < 120 ? offset + 50 : null,
      });
    });
    await pumpTable(tester, backend);

    // 首屏仍可定位固定名称列与表头，任务名称在左侧常驻。
    expect(find.text('任务'), findsOneWidget);
    expect(find.text('名称'), findsOneWidget);
    expect(find.text('窄屏任务'), findsOneWidget);
    expect(find.text('第 1 / 3 页'), findsOneWidget);

    // 待审类型具体化并标记冻结；全天日期不补造时刻；逾期只按有效截止。
    expect(find.text('修改任务申请（冻结）'), findsOneWidget);
    expect(find.text('审核中'), findsNothing);
    expect(find.text('2026-12-24'), findsOneWidget);
    expect(find.textContaining('2026-12-24 '), findsNothing);
    expect(find.text('已逾期'), findsOneWidget, reason: '已完成任务不计逾期');
    expect(find.text('已完成'), findsOneWidget);

    expect(find.text('跨页父任务'), findsOneWidget);
    expect(find.text('parent-1'), findsNothing);
    expect(find.text('—'), findsWidgets);
    // 无权父任务不泄露标识。
    expect(find.text('无权查看'), findsOneWidget);
    expect(find.textContaining('secret-parent'), findsNothing);

    // 数据区横向滚动，右侧表头随之一起移动并可定位。
    final parentHeaderBefore = tester.getTopLeft(find.text('上级任务')).dx;
    await tester.drag(
      find.byKey(const ValueKey('task-table-body-scroll')),
      const Offset(-4000, 0),
    );
    await tester.pumpAndSettle();
    final parentHeaderAfter = tester.getTopLeft(find.text('上级任务')).dx;
    expect(parentHeaderAfter, lessThan(parentHeaderBefore));
    expect(find.text('上级任务').hitTestable(), findsOneWidget);

    // 列头排序：先回到第一页，同名再次点击切换降序，并持久化偏好。
    await tester.tap(find.widgetWithText(TextButton, '下一页'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 页'), findsOneWidget);
    expect(backend.requestsFor('GET', '/tasks/table').last.query['offset'], 50);

    await tester.tap(find.text('名称'));
    await tester.pumpAndSettle();
    var request = backend.requestsFor('GET', '/tasks/table').last;
    expect(request.query['sort'], 'title');
    expect(request.query['direction'], 'asc');
    expect(request.query['offset'], 0);
    expect(find.text('第 1 / 3 页'), findsOneWidget);
    expect(find.text('▲'), findsOneWidget);

    await tester.tap(find.text('名称'));
    await tester.pumpAndSettle();
    request = backend.requestsFor('GET', '/tasks/table').last;
    expect(request.query['sort'], 'title');
    expect(request.query['direction'], 'desc');
    expect(find.text('▼'), findsOneWidget);

    final prefs = await AppPreferences.load('u1');
    final saved = jsonDecode(prefs.getString('tasksTable.filters')!) as Map;
    expect(saved['sort'], 'title');
    expect(saved['direction'], 'desc');
    expect(tester.takeException(), isNull);
  });

  testWidgets('打开任务详情返回后保留筛选条件与页码', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = tableBackend();
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/tasks/table',
      routes: [
        GoRoute(
          path: '/tasks/table',
          builder: (context, state) => const TaskTablePage(),
        ),
        GoRoute(
          path: '/tasks/:id',
          builder: (context, state) => Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('任务详情 ${state.pathParameters['id']}'),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('返回表单'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: PandoraTheme.build(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('我负责'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
    expect(backend.requestsFor('GET', '/tasks/table').last.query['relation'], 'assigned');

    await tester.tap(find.widgetWithText(TextButton, '下一页'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 页'), findsOneWidget);

    final requestCount = backend.requestsFor('GET', '/tasks/table').length;
    final before = backend.requestsFor('GET', '/tasks/table').last;
    await tester.tap(find.byKey(const ValueKey('task-table-row-t50')));
    await tester.pumpAndSettle();
    expect(find.text('任务详情 t50'), findsOneWidget);

    await tester.tap(find.text('返回表单'));
    await tester.pumpAndSettle();

    expect(find.text('第 2 / 3 页'), findsOneWidget);
    expect(
      backend.requestsFor('GET', '/tasks/table').length,
      requestCount,
      reason: '返回表单不应重新请求或丢失浏览位置',
    );
    final after = backend.requestsFor('GET', '/tasks/table').last;
    expect(after.query['relation'], 'assigned');
    expect(after.query['offset'], 50);
    expect(after.query['sort'], before.query['sort']);
    expect(after.query['direction'], before.query['direction']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情删除末页唯一任务后保留查询并回到有效页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPreferences.load('u1');
    await prefs.setString(
      'tasksTable.filters',
      jsonEncode({
        'relation': 'assigned',
        'completion': 'unfinished',
        'q': '任务',
        'sort': 'title',
        'direction': 'desc',
        'from': '2026-11-10',
      }),
    );
    await prefs.setString('tasksTable.pageIndex', '1');
    var total = 51;
    var progressNote = '';
    Map<String, Object?> lastTask() => {
      ...tableTask(50),
      'progressNote': progressNote,
      'rowVersion': progressNote.isEmpty ? 1 : 2,
    };
    final backend = FakeBackend();
    backend.on('GET', '/tasks/table', (request) {
      final offset = request.query['offset'] as int;
      final limit = request.query['limit'] as int;
      final end = (offset + limit).clamp(0, total);
      return FakeResponse({
        'items': [
          for (var index = offset; index < end; index++)
            if (index == 50)
              lastTask()
            else
              {...tableTask(index), 'executionState': 'todo'},
        ],
        'total': total,
      });
    });
    backend.on('GET', '/tasks/t50', (_) => FakeResponse(lastTask()));
    backend.on('GET', '/tasks/t50/comments', (_) => FakeResponse({'items': []}));
    backend.on('POST', '/tasks/reviewer-preview', (_) => FakeResponse({}));
    backend.on('PATCH', '/tasks/t50', (_) {
      progressNote = '已更新进展';
      return FakeResponse({'taskId': 't50', 'outcome': 'direct'});
    });
    backend.on('DELETE', '/tasks/t50', (_) {
      total = 50;
      return FakeResponse({'ok': true});
    });
    await pumpRoutedTable(tester, backend);

    expect(find.text('第 2 / 2 页'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '未提交的搜索');
    await tester.tap(find.byKey(const ValueKey('task-table-row-t50')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('提交进展'));
    await tester.tap(find.text('提交进展'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '已更新进展',
    );
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pumpAndSettle();
    expect(backend.requestsFor('PATCH', '/tasks/t50'), hasLength(1));
    expect(find.text('已更新进展'), findsOneWidget);
    expect(backend.requestsFor('GET', '/tasks/table'), hasLength(1));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(backend.requestsFor('GET', '/tasks/table'), hasLength(2));
    expect(find.text('第 2 / 2 页'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('task-table-row-t50')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('删除任务'));
    await tester.tap(find.text('删除任务'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(backend.requestsFor('DELETE', '/tasks/t50'), hasLength(1));
    expect(find.text('任务详情'), findsNothing);
    final queries = backend
        .requestsFor('GET', '/tasks/table')
        .map((request) => request.query)
        .toList();
    expect(queries.map((query) => query['offset']), [50, 50, 50, 0]);
    expect(queries.first['q'], '任务');
    expect(queries.first['relation'], 'assigned');
    expect(queries.first['sort'], 'title');
    expect(queries.first['direction'], 'desc');
    for (final query in queries.skip(1)) {
      expect(query, {...queries.first, 'offset': query['offset']});
    }
    expect(find.text('任务 050'), findsNothing);
    expect(find.text('任务 000'), findsOneWidget);
    expect(find.text('第 1 / 1 页'), findsOneWidget);
    expect(prefs.getString('tasksTable.pageIndex'), '0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情仅调整排期后保留任务表单查询和页码并显示全天截止', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPreferences.load('u1');
    await prefs.setString(
      'tasksTable.filters',
      jsonEncode({
        'relation': 'assigned',
        'completion': 'unfinished',
        'q': '任务',
        'sort': 'title',
        'direction': 'desc',
      }),
    );
    await prefs.setString('tasksTable.pageIndex', '1');
    final backend = FakeBackend();
    var allDay = false;
    Map<String, Object?> scheduledTask() => {
      ...tableTask(50),
      'editableFields': ['allDay', 'startAt', 'dueAt', 'startDate', 'dueDate'],
      if (allDay) ...{
        'allDay': true,
        'startAt': null,
        'dueAt': null,
        'startDate': '2026-11-10',
        'dueDate': '2026-11-11',
        'rowVersion': 2,
      },
    };
    backend.on(
      'GET',
      '/tasks/table',
      (_) => FakeResponse({'items': [scheduledTask()], 'total': 51}),
    );
    backend.on(
      'GET',
      '/tasks/t50',
      (_) => FakeResponse(scheduledTask(), etag: allDay ? '"2"' : '"1"'),
    );
    backend.on('GET', '/tasks/t50/comments', (_) => FakeResponse({'items': []}));
    backend.on('GET', '/assignee-candidates', (_) => FakeResponse({'items': []}));
    backend.on('GET', '/tags', (_) => FakeResponse({'items': []}));
    backend.on('POST', '/tasks/reviewer-preview', (_) => FakeResponse({}));
    backend.on('PATCH', '/tasks/t50', (request) {
      expect(request.jsonBody, {
        'command': 'reschedule',
        'allDay': true,
        'startDate': '2026-11-10',
        'dueDate': '2026-11-11',
        'reason': '调整为全天',
      });
      allDay = true;
      return FakeResponse({'taskId': 't50', 'outcome': 'direct'}, etag: '"2"');
    });
    await pumpRoutedTable(tester, backend);

    List<FakeRequest> tableRequests() => backend.requestsFor('GET', '/tasks/table');
    final originalQuery = tableRequests().single.query;
    expect(originalQuery['relation'], 'assigned');
    expect(originalQuery['sort'], 'title');
    expect(originalQuery['direction'], 'desc');
    expect(originalQuery['offset'], 50);
    expect(find.text('第 2 / 2 页'), findsOneWidget);
    expect(find.text('2026-11-11 18:00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('task-table-row-t50')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('调整排期'));
    await tester.tap(find.text('调整排期'));
    await tester.pumpAndSettle();
    expect(find.byType(TaskEditPage), findsOneWidget);
    await tester.tap(find.text('全天'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '调整为全天');
    await tester.ensureVisible(find.text('保存修改'));
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(backend.requestsFor('PATCH', '/tasks/t50'), hasLength(1));
    expect(find.text('已直接生效'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byType(TaskDetailPage), findsOneWidget);
    expect(find.textContaining('2026-11-11（全天）'), findsWidgets);
    expect(find.text('标签一'), findsOneWidget);
    expect(find.text('待开始'), findsOneWidget);
    expect(find.text('全天'), findsNothing);
    expect(tableRequests(), hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(tableRequests(), hasLength(2));
    expect(tableRequests().last.query, originalQuery);
    expect(find.text('第 2 / 2 页'), findsOneWidget);
    expect(find.text('2026-11-11 18:00'), findsNothing);
    expect(find.text('2026-11-11（全天）'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('截止列用有效截止：公司时区、全天口径，待审提议不覆盖', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = FakeBackend();
    backend.on('GET', '/tasks/table', (_) => FakeResponse({
      'items': [
        {
          ...tableTask(0),
          'dueAt': '2026-11-11T10:00:00Z',
          'pending': true,
          'frozen': true,
          'pendingKind': 'reschedule',
          'pendingRequestId': 'r-pending',
          'pendingSchedule': {'dueAt': '2026-11-20T10:00:00Z'},
        },
        {
          ...tableTask(1),
          'title': '全天任务',
          'allDay': true,
          'startAt': null,
          'dueAt': null,
          'startDate': '2026-11-10',
          'dueDate': '2026-11-12',
        },
      ],
      'total': 2,
      'limit': 50,
      'offset': 0,
      'nextOffset': null,
    }));
    await pumpTable(tester, backend);
    expect(find.text('2026-11-11 18:00'), findsOneWidget, reason: '定时截止用公司时区');
    expect(find.textContaining('2026-11-20'), findsNothing, reason: '待审提议不取代有效截止');
    expect(find.text('2026-11-12（全天）'), findsOneWidget, reason: '全天按结束日');
    expect(find.text('2026-11-10'), findsOneWidget, reason: '全天开始只显示存储日期，不补造时刻');
    expect(find.textContaining('2026-11-12 '), findsNothing, reason: '全天截止不伪造时刻');
    expect(find.text('排期调整申请（冻结）'), findsOneWidget, reason: '待审类型具体且含冻结');
    expect(find.text('排期'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
