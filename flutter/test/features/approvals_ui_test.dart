import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/router/read_context.dart';
import 'package:pandora_employee/features/approvals/domain/approval_request.dart';
import 'package:pandora_employee/features/approvals/presentation/approvals_pages.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets('通知来源的本人待审申请不显示撤销入口', (tester) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r-notice',
      (_) => FakeResponse({
        'requestId': 'r-notice',
        'taskId': 't1',
        'title': '通知中的申请',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'versionNo': 2,
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const ApprovalDetailPage(
          requestId: 'r-notice',
          showWithdrawAction: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('通知中的申请'), findsOneWidget);
    expect(find.text('撤销申请'), findsNothing);
    expect(find.text('版本 2'), findsNothing);
  });

  testWidgets('审核人看到逐字段原上新下与有序集合变化，批准使用申请版本', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend();
    var decided = false;
    Map<String, Object?> requestBody() => {
      'requestId': 'r1',
      'taskId': 't1',
      'kind': 'change',
      'status': decided ? 'approved' : 'pending',
      'comment': decided ? '同意调整' : null,
      'applicantId': 'u1',
      'currentReviewerId': 'm1',
      'rowVersion': decided ? 4 : 3,
      'title': '第一幕分镜节奏',
      'versionNo': 2,
      'createdAt': '2026-11-10T06:00:00Z',
      'applicableDeadline': '2026-11-15T10:00:00Z',
      'participants': [
        {'id': 'u1', 'displayName': '亚里士多德'},
        {'id': 'm1', 'displayName': '柏拉图'},
        {'id': 'u2', 'displayName': '阿基米德'},
      ],
      'proposedVersion': {
        'id': 'v2',
        'title': '第一幕分镜节奏（修订）',
        'assigneeIds': ['u2', 'u1'],
        'tags': [
          {'id': 'tag1', 'name': '重点镜头', 'color': '#F6D5D2'},
        ],
      },
      'baseVersion': {
        'id': 'v1',
        'title': '第一幕分镜节奏',
        'assigneeIds': ['u1', 'u2'],
        'tags': [],
      },
      'diff': [
        {'field': 'title', 'before': '第一幕分镜节奏', 'after': '第一幕分镜节奏（修订）'},
        {'field': 'assigneeIds', 'before': 'u1,u2', 'after': 'u2,u1'},
        {'field': 'tagIds', 'before': '', 'after': 'tag1'},
      ],
    };

    backend.on('GET', '/approval-requests/r1', (request) async {
      return FakeResponse(requestBody(), etag: decided ? '"4"' : '"3"');
    });
    backend.on('PATCH', '/approval-requests/r1', (request) async {
      decided = true;
      return FakeResponse({
        'taskId': 't1',
        'requestId': 'r1',
        'status': 'approved',
        'requestStatus': 'approved',
        'rowVersion': 4,
      });
    });

    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r1')),
    );
    await tester.pumpAndSettle();

    expect(find.text('逐字段原上新下'), findsOneWidget);
    expect(find.text('版本 2'), findsNothing);
    expect(find.text('仅顺序变化'), findsOneWidget);
    expect(find.textContaining('原：第一幕分镜节奏'), findsOneWidget);
    expect(find.textContaining('新：第一幕分镜节奏（修订）'), findsOneWidget);
    expect(find.textContaining('1. 亚里士多德'), findsWidgets);
    expect(find.widgetWithText(FilledButton, '批准'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '批准'));
    await tester.pumpAndSettle();

    final patches = backend.requestsFor('PATCH', '/approval-requests/r1');
    expect(patches, hasLength(1));
    expect(patches.single.jsonBody['decision'], 'approve');
    expect(patches.single.headers['If-Match'], '"3"');
    expect(patches.single.headers['Idempotency-Key'], isNotNull);
    expect(
      find.widgetWithText(FilledButton, '批准'),
      findsNothing,
      reason: '已处理申请不再显示裁决按钮',
    );
    expect(find.text('已通过'), findsOneWidget);
    expect(find.text('同意调整'), findsOneWidget);
  });

  testWidgets('申请人只看到自身提议与撤销，不显示审核 diff', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend();
    backend.on('GET', '/approval-requests/r2', (request) async {
      return FakeResponse({
        'requestId': 'r2',
        'taskId': 't2',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '我的任务',
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'proposedVersion': {
          'id': 'v9',
          'title': '我的任务（修订）',
          'assigneeIds': ['u1'],
          'tags': [],
          'progressNote': '已完成初稿',
        },
      }, etag: '"1"');
    });

    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r2')),
    );
    await tester.pumpAndSettle();

    expect(find.text('本次提交内容'), findsOneWidget);
    expect(find.text('逐字段原上新下'), findsNothing);
    expect(find.text('撤销申请'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '批准'), findsNothing);
    expect(find.textContaining('已完成初稿'), findsOneWidget);
  });

  testWidgets('无有效旧版的新建申请直接呈现提议，不显示空对比', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r3',
      (_) async => FakeResponse({
        'requestId': 'r3',
        'taskId': 't3',
        'kind': 'create',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '新建任务申请',
        'baseVersionId': null,
        'diff': [],
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'proposedVersion': {
          'id': 'v1',
          'title': '新建任务申请',
          'description': '提议中的任务说明',
          'assigneeIds': ['u1'],
          'tags': [],
          'allDay': false,
          'startAt': '2026-11-10T02:00:00Z',
          'dueAt': '2026-11-11T10:00:00Z',
        },
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r3')),
    );
    await tester.pumpAndSettle();
    // 任务名称恰好与申请类型同名时，仍能从类型标识读出「新建任务申请」。
    final typeLabel = tester.widget<Text>(
      find.byKey(const ValueKey('approval-application-type-label')),
    );
    expect(typeLabel.data, '新建任务申请');
    expect(find.text('新建任务申请'), findsWidgets, reason: '类型标识与同名任务标题并存');
    expect(find.text('本次新建提议'), findsOneWidget);
    expect(find.textContaining('提议中的任务说明'), findsOneWidget);
    expect(find.textContaining('没有字段差异'), findsNothing);
    expect(find.textContaining('没有可比较'), findsNothing);
    expect(find.text('逐字段原上新下'), findsNothing);
    expect(find.text('展开原有效版本'), findsNothing);
    expect(find.widgetWithText(FilledButton, '批准'), findsOneWidget);
  });

  testWidgets('有旧版但空差异如实显示，并可展开原有效版本与完整提议', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r4',
      (_) async => FakeResponse({
        'requestId': 'r4',
        'taskId': 't4',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '同值修改申请',
        'baseVersionId': 'v1',
        'diff': [],
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersion': {
          'id': 'v1',
          'title': '原有效标题',
          'description': '原有效说明',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '原有效标题',
          'description': '提议中的新说明',
          'assigneeIds': ['u1'],
          'tags': [],
        },
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r4')),
    );
    await tester.pumpAndSettle();
    expect(find.text('修改任务申请'), findsOneWidget);
    expect(find.text('本次修改申请没有可比较的字段变化，任务资料保持不变。'), findsOneWidget);
    expect(find.text('该申请有原有效版本，但没有可比较的字段变化。'), findsNothing);
    expect(find.text('展开原有效版本'), findsOneWidget);
    expect(find.text('展开本次完整提议'), findsOneWidget);
    await tester.tap(find.text('展开原有效版本'));
    await tester.pumpAndSettle();
    expect(find.text('原有效说明'), findsOneWidget);
    await tester.tap(find.text('展开本次完整提议'));
    await tester.pumpAndSettle();
    expect(find.text('提议中的新说明'), findsOneWidget);
    expect(find.textContaining('原：'), findsNothing);
  });

  testWidgets('申请人只看到自己的提议，即使载荷含旧版与差异也不显示审核对比', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r5',
      (_) async => FakeResponse({
        'requestId': 'r5',
        'taskId': 't5',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '我的申请',
        'baseVersionId': 'v1',
        'diff': [
          {'field': 'title', 'before': '旧标题', 'after': '我的申请'},
        ],
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersion': {
          'id': 'v1',
          'title': '不应展示的旧版标题',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '我的申请',
          'description': '我自己填写的说明',
          'assigneeIds': ['u1'],
          'tags': [],
        },
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r5')),
    );
    await tester.pumpAndSettle();
    expect(find.text('本次提交内容'), findsOneWidget);
    expect(find.textContaining('我自己填写的说明'), findsOneWidget);
    expect(find.text('逐字段原上新下'), findsNothing);
    expect(find.text('展开原有效版本'), findsNothing);
    expect(find.textContaining('不应展示的旧版标题'), findsNothing);
    expect(find.text('撤销申请'), findsOneWidget);
  });

  testWidgets('审核人变化后不显示对比或裁决，只保留安全摘要', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r6',
      (_) async => FakeResponse({
        'requestId': 'r6',
        'taskId': 't6',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u2',
        'currentReviewerId': 'm2',
        'rowVersion': 1,
        'title': '已换审核人的申请',
        'baseVersionId': 'v1',
        'diff': [
          {'field': 'title', 'before': '旧标题', 'after': '新标题'},
        ],
        'participants': [
          {'id': 'u2', 'displayName': '阿基米德'},
          {'id': 'm2', 'displayName': '新审核人'},
          {'id': 'm1', 'displayName': '旧审核人'},
        ],
        'baseVersion': {'id': 'v1', 'title': '旧标题'},
        'proposedVersion': {'id': 'v2', 'title': '新标题'},
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r6')),
    );
    await tester.pumpAndSettle();
    expect(find.text('逐字段原上新下'), findsNothing);
    expect(find.text('展开原有效版本'), findsNothing);
    expect(find.widgetWithText(FilledButton, '批准'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '拒绝'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('只读入口展示授权对比但不出现裁决按钮', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r7',
      (_) async => FakeResponse({
        'requestId': 'r7',
        'taskId': 't7',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '只读查看申请',
        'baseVersionId': 'v1',
        'diff': [
          {'field': 'title', 'before': '旧标题', 'after': '新标题'},
        ],
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersion': {
          'id': 'v1',
          'title': '旧标题',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '新标题',
          'assigneeIds': ['u1'],
          'tags': [],
        },
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const ApprovalDetailPage(
          requestId: 'r7',
          readContext: SubordinateReadContext(
            personId: 'u1',
            personName: '下属',
            chainOrigin: 'me',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('逐字段原上新下'), findsOneWidget);
    expect(find.text('展开原有效版本'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '批准'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '拒绝'), findsNothing);
    expect(find.textContaining('只读浏览'), findsOneWidget);
  });

  test('申请类型统一业务文案覆盖所有类型，未知类型回退可读中文', () {
    const expected = {
      'create': '新建任务申请',
      'change': '修改任务申请',
      'progress': '进展更新申请',
      'complete': '完成任务申请',
      'reopen': '重开任务申请',
      'handover': '任务交接申请',
      'reschedule': '排期调整申请',
    };
    for (final entry in expected.entries) {
      final request = ApprovalRequest(
        requestId: 'r',
        taskId: 't',
        kind: entry.key,
        status: 'pending',
      );
      expect(request.kindLabel, entry.value, reason: entry.key);
    }
    for (final unknown in ['archived', '', 'unknown-kind']) {
      final request = ApprovalRequest(
        requestId: 'r',
        taskId: 't',
        kind: unknown,
        status: 'pending',
      );
      expect(request.kindLabel, '任务申请', reason: '未知类型不能直出英文或留空');
    }
  });

  test('完成说明只认 kind=complete 的任务记录，兼容缺失 kind', () {
    final request = ApprovalRequest.fromJson({
      'requestId': 'r-records',
      'taskId': 't-records',
      'kind': 'complete',
      'status': 'approved',
      'comment': '审核人的决定意见',
      'records': [
        {
          'id': 'rec-0',
          'kind': 'change',
          'body': '上一轮修改记录',
          'createdAt': '2026-11-10T06:00:00Z',
        },
        {
          'id': 'rec-1',
          'kind': 'complete',
          'body': '完成说明正文',
          'createdAt': '2026-11-11T06:00:00Z',
        },
      ],
    });
    expect(request.records[1].kind, 'complete');
    expect(request.completionNote, '完成说明正文');

    final legacy = ApprovalRequest.fromJson({
      'requestId': 'r-legacy',
      'taskId': 't-legacy',
      'kind': 'complete',
      'status': 'approved',
      'records': [
        {'id': 'rec-2', 'body': '没有类型的历史正文'},
      ],
    });
    expect(legacy.records.single.kind, isNull);
    expect(legacy.completionNote, isNull, reason: '不能把无法确认类型的正文当完成说明');
  });

  testWidgets('列表在各类申请与可见状态下显示统一类型和独立状态', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Map<String, Object?> summary(
      String id,
      String kind,
      String status,
      String title,
    ) => {
      'requestId': id,
      'taskId': 't-$id',
      'kind': kind,
      'status': status,
      'title': title,
      'applicantId': 'u1',
      'currentReviewerId': 'm1',
      'rowVersion': 1,
    };

    final items = [
      summary('r-create', 'create', 'pending', '创建待审任务'),
      summary('r-change', 'change', 'approved', '修改已通过任务'),
      summary('r-progress', 'progress', 'rejected', '进展已拒绝任务'),
      summary('r-complete', 'complete', 'pending', '完成待审任务'),
      summary('r-reopen', 'reopen', 'withdrawn', '重开已撤销任务'),
      summary('r-handover', 'handover', 'direct', '交接直接生效任务'),
      summary('r-reschedule', 'reschedule', 'expired', '排期已失效任务'),
    ];
    final backend = FakeBackend();
    backend.on('GET', '/approval-requests', (request) {
      if (request.query['mine'] == 'reviewer') {
        return FakeResponse({
          'items': const [],
          'total': 0,
          'nextOffset': null,
        });
      }
      return FakeResponse({
        'items': items,
        'total': items.length,
        'nextOffset': null,
      });
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const ApprovalsPage()));
    await tester.pumpAndSettle();

    for (final label in [
      '新建任务申请',
      '修改任务申请',
      '进展更新申请',
      '完成任务申请',
      '重开任务申请',
      '任务交接申请',
      '排期调整申请',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '列表应显示 $label');
    }
    expect(find.text('待审核'), findsWidgets);
    expect(find.text('已通过'), findsOneWidget);
    expect(find.text('已拒绝'), findsOneWidget);
    expect(find.text('已撤销'), findsOneWidget);
    expect(find.text('已失效'), findsOneWidget);
    expect(find.text('已直接生效'), findsOneWidget);
    expect(find.text('完成'), findsNothing, reason: '不能只显示短类型词');
    expect(find.text('新建'), findsNothing, reason: '不能只显示短类型词');
    expect(find.text('完成待审任务'), findsOneWidget);
  });

  testWidgets('详情对每种申请类型都显示统一业务名称，任务名与状态各自独立', (tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const expected = {
      'create': '新建任务申请',
      'change': '修改任务申请',
      'progress': '进展更新申请',
      'complete': '完成任务申请',
      'reopen': '重开任务申请',
      'handover': '任务交接申请',
      'reschedule': '排期调整申请',
    };
    var currentKind = 'create';
    final backend = FakeBackend();
    backend.on('GET', '/approval-requests/r-kind', (_) {
      final hasBase = currentKind != 'create';
      return FakeResponse({
        'requestId': 'r-kind',
        'taskId': 't-kind',
        'kind': currentKind,
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '统一命名的任务标题',
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'proposedVersion': {
          'id': 'v2',
          'title': '统一命名的任务标题',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        if (hasBase) 'baseVersionId': 'v1',
        if (hasBase)
          'baseVersion': {
            'id': 'v1',
            'title': '统一命名的任务标题',
            'assigneeIds': ['u1'],
            'tags': [],
          },
        'diff': [],
      });
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);

    for (final entry in expected.entries) {
      currentKind = entry.key;
      await tester.pumpWidget(
        wrapWithScope(
          container,
          ApprovalDetailPage(key: ValueKey(entry.key), requestId: 'r-kind'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(entry.value),
        findsOneWidget,
        reason: '详情应显示 ${entry.value}',
      );
      expect(find.text('申请类型'), findsOneWidget);
      expect(find.text('统一命名的任务标题'), findsWidgets);
      expect(find.text('待审核'), findsOneWidget);
      expect(find.text(entry.key), findsNothing, reason: '不能直出协议枚举');
    }
  });

  testWidgets('完成申请无差异时先说明业务后果并展示获授权完成说明', (tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r8',
      (_) async => FakeResponse({
        'requestId': 'r8',
        'taskId': 't8',
        'kind': 'complete',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 2,
        'title': '外景拍摄',
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersionId': 'v1',
        'baseVersion': {
          'id': 'v1',
          'title': '外景拍摄',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '外景拍摄',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'diff': [],
        'records': [
          {'id': 'rec-1', 'kind': 'complete', 'body': '所有镜头已拍完，场记已核对。'},
          {'id': 'rec-0', 'kind': 'change', 'body': '上一轮修改记录'},
        ],
      }, etag: '"2"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r8')),
    );
    await tester.pumpAndSettle();

    expect(find.text('完成任务申请'), findsOneWidget);
    expect(find.text('外景拍摄'), findsOneWidget);
    expect(find.text('待审核'), findsOneWidget);
    final outcome = tester.widget<Text>(
      find.byKey(const ValueKey('approval-completion-outcome')),
    );
    expect(outcome.data, contains('任务将标记为已完成并生效'));
    final note = tester.widget<Text>(
      find.byKey(const ValueKey('approval-completion-note')),
    );
    expect(note.data, '所有镜头已拍完，场记已核对。');
    expect(find.text('所有镜头已拍完，场记已核对。'), findsOneWidget);
    expect(find.text('上一轮修改记录'), findsOneWidget);
    expect(find.text('逐字段原上新下'), findsNothing, reason: '无差异不显示空对比');
    expect(find.textContaining('没有可比较的字段变化'), findsNothing);
    expect(find.textContaining('没有字段级差异'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '批准'), findsOneWidget);
  });

  testWidgets('完成申请缺少完成说明时如实提示，不把审核意见当完成说明', (tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r9',
      (_) async => FakeResponse({
        'requestId': 'r9',
        'taskId': 't9',
        'kind': 'complete',
        'status': 'approved',
        'comment': '同意完成，材料齐全。',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 3,
        'title': '补拍收尾',
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersionId': 'v1',
        'baseVersion': {
          'id': 'v1',
          'title': '补拍收尾',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '补拍收尾',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'diff': [],
        'records': [
          {'id': 'rec-2', 'kind': 'change', 'body': '历史修改记录'},
        ],
      }, etag: '"3"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r9')),
    );
    await tester.pumpAndSettle();

    final note = tester.widget<Text>(
      find.byKey(const ValueKey('approval-completion-note')),
    );
    expect(note.data, '提交人未提供完成说明。');
    expect(find.text('提交人未提供完成说明。'), findsOneWidget);
    expect(find.text('同意完成，材料齐全。'), findsOneWidget, reason: '决定意见仍作处理意见展示');
    expect(find.text('历史修改记录'), findsOneWidget);
    expect(find.text('逐字段原上新下'), findsNothing);
    expect(find.textContaining('没有可比较'), findsNothing);
    expect(find.widgetWithText(FilledButton, '批准'), findsNothing);
  });

  testWidgets('申请人查看完成申请只见自身提议、完成说明与结果', (tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r10',
      (_) async => FakeResponse({
        'requestId': 'r10',
        'taskId': 't10',
        'kind': 'complete',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '我的完成申请',
        'baseVersionId': 'v1',
        'diff': [
          {'field': 'title', 'before': '不应展示的旧版标题', 'after': '我的完成申请'},
        ],
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersion': {
          'id': 'v1',
          'title': '不应展示的旧版标题',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '我的完成申请',
          'description': '我填写的完成内容',
          'assigneeIds': ['u1'],
          'tags': [],
        },
        'records': [
          {'id': 'rec-3', 'kind': 'complete', 'body': '我填写的完成说明'},
        ],
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r10')),
    );
    await tester.pumpAndSettle();

    expect(find.text('完成任务申请'), findsOneWidget);
    expect(find.text('本次提交内容'), findsOneWidget);
    expect(find.textContaining('我填写的完成内容'), findsOneWidget);
    final note = tester.widget<Text>(
      find.byKey(const ValueKey('approval-completion-note')),
    );
    expect(note.data, '我填写的完成说明');
    expect(find.text('逐字段原上新下'), findsNothing);
    expect(find.text('展开原有效版本'), findsNothing);
    expect(find.textContaining('不应展示的旧版标题'), findsNothing);
    expect(find.widgetWithText(FilledButton, '批准'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '拒绝'), findsNothing);
    expect(find.text('撤销申请'), findsOneWidget);
  });

  testWidgets('修改申请只列实际变化字段，无差异字段不进入对比', (tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend();
    backend.on(
      'GET',
      '/approval-requests/r11',
      (_) async => FakeResponse({
        'requestId': 'r11',
        'taskId': 't11',
        'kind': 'change',
        'status': 'pending',
        'applicantId': 'u1',
        'currentReviewerId': 'm1',
        'rowVersion': 1,
        'title': '新标题',
        'participants': [
          {'id': 'u1', 'displayName': '亚里士多德'},
          {'id': 'u2', 'displayName': '阿基米德'},
          {'id': 'm1', 'displayName': '柏拉图'},
        ],
        'baseVersionId': 'v1',
        'baseVersion': {
          'id': 'v1',
          'title': '旧标题',
          'description': '未变化的说明',
          'assigneeIds': ['u1', 'u2'],
          'tags': [],
        },
        'proposedVersion': {
          'id': 'v2',
          'title': '新标题',
          'description': '未变化的说明',
          'assigneeIds': ['u2', 'u1'],
          'tags': [],
        },
        'diff': [
          {'field': 'title', 'before': '旧标题', 'after': '新标题'},
          {'field': 'assigneeIds', 'before': 'u1,u2', 'after': 'u2,u1'},
        ],
      }, etag: '"1"'),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(id: 'm1', role: 'team_head'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const ApprovalDetailPage(requestId: 'r11')),
    );
    await tester.pumpAndSettle();

    expect(find.text('修改任务申请'), findsOneWidget);
    expect(find.text('逐字段原上新下'), findsOneWidget);
    expect(find.text('标题'), findsOneWidget);
    expect(find.textContaining('原：旧标题'), findsOneWidget);
    expect(find.textContaining('新：新标题'), findsOneWidget);
    expect(find.text('仅顺序变化'), findsOneWidget, reason: '纯顺序调整仍要可辨');
    expect(find.text('说明'), findsNothing, reason: '未变化字段不进入对比');
    expect(find.textContaining('未变化的说明'), findsNothing);
    expect(find.widgetWithText(FilledButton, '批准'), findsOneWidget);
  });
}
