import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pandora_employee/core/providers.dart';
import 'package:pandora_employee/core/theme/pandora_theme.dart';
import 'package:pandora_employee/features/business/presentation/business_pages.dart';
import 'package:pandora_employee/features/shell/destination_pages.dart';

import '../support/test_harness.dart';

Map<String, Object?> _permissions({
  bool founder = false,
  bool entryVisible = true,
  Map<String, Object?> permissions = const {},
}) => {
  'founder': founder,
  'entryVisible': entryVisible,
  'permissions': permissions,
};

Map<String, Object?> _grant(String scope, [List<String> ids = const []]) => {
  'granted': true,
  'scopeType': scope,
  'customerIds': ids,
};

Map<String, Object?> _customerDetail() => {
  'id': 'c1',
  'kind': 'personal',
  'name': '林舟',
  'phone': '13800009901',
  'email': 'linzhou@example.test',
  'serviceNeed': '年度观影',
  'rowVersion': 1,
  'profileReadable': true,
  'contacts': const [],
  'businessRecords': const [],
  'memberships': [
    {
      'id': 'm1',
      'customerId': 'c1',
      'membershipType': '演出年卡',
      'startDate': '2026-01-01',
      'endDate': '2026-12-31',
      'status': 'active',
      'rowVersion': 1,
      'benefits': [
        {
          'id': 'b1',
          'name': '演出核销',
          'fulfillmentMode': 'quota',
          'quotaTotal': 12,
          'usedCount': 2,
          'remaining': 10,
          'completedOn': null,
          'fulfillments': const [],
        },
        {
          'id': 'b2',
          'name': '工作坊服务',
          'fulfillmentMode': 'completion',
          'quotaTotal': 0,
          'usedCount': 0,
          'remaining': 0,
          'completedOn': null,
          'fulfillments': const [],
        },
      ],
    },
  ],
};

void main() {
  testWidgets(
    'Me shows the single customer workspace entry only when authorized',
    (tester) async {
      final refresh = Completer<FakeResponse>();
      var requests = 0;
      Future<void> pumpWith(bool visible) async {
        final backend = FakeBackend();
        backend.on(
          'GET',
          '/crm/summary',
          (_) {
            if (++requests > 1) return refresh.future;
            return FakeResponse(_permissions(entryVisible: visible));
          },
        );
        backend.on(
          'GET',
          '/me/profile',
          (_) => FakeResponse({
            'id': 'u1',
            'displayName': '亚里士多德',
            'role': 'employee',
            'departmentName': '故事部',
            'teamName': '分镜组',
            'positionName': '动画师',
          }),
        );
        final container = buildTestContainer(
          backend: backend,
          user: employeeUser(),
          accountEpoch: () => 1,
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(wrapWithScope(container, const MePage()));
        await tester.pumpAndSettle();
      }

      await pumpWith(true);
      expect(find.text('客户管理'), findsOneWidget);
      expect(find.text('公司标签'), findsNothing);
      expect(find.text('通知中心'), findsOneWidget);
      final position = tester.getTopLeft(find.text('通知中心'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(requests, greaterThan(1));
      expect(find.text('客户管理'), findsOneWidget);
      expect(tester.getTopLeft(find.text('通知中心')), position);
      refresh.complete(FakeResponse(_permissions(entryVisible: false)));
      await tester.pumpAndSettle();
      expect(find.text('客户管理'), findsNothing);
    },
  );

  testWidgets('Me hides the workspace with no module authority', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse(_permissions(entryVisible: false)),
    );
    backend.on(
      'GET',
      '/me/profile',
      (_) => FakeResponse({
        'id': 'u1',
        'displayName': '亚里士多德',
        'role': 'employee',
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const MePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户管理'), findsNothing);
  });

  testWidgets(
    'a direct view route is refused when the current grant does not cover it',
    (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/business/permissions',
        (_) => FakeResponse(
          _permissions(permissions: {'customer_read': _grant('all')}),
        ),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
        accountEpoch: () => 1,
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(
          container,
          const BusinessWorkspacePage(initialView: 'grants'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('当前账号无权访问该业务视图。'), findsOneWidget);
    },
  );

  testWidgets('read-only customer workspace hides every write action', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'customer_read': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/customers/c1',
      (_) => FakeResponse(_customerDetail()),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const BusinessCustomerPage(customerId: 'c1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('剩余 10 / 12 次'), findsOneWidget);
    expect(find.text('联系人'), findsNothing);
    expect(find.text('未完成'), findsOneWidget);
    expect(find.text('登记使用'), findsNothing);
    expect(find.text('登记完成'), findsNothing);
    expect(find.text('新增'), findsNothing);
  });

  testWidgets('customer write grant exposes customer and fulfillment actions', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'customer_write': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/customers/c1',
      (_) => FakeResponse(_customerDetail()),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const BusinessCustomerPage(customerId: 'c1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('登记使用'), findsOneWidget);
    expect(find.text('登记完成'), findsOneWidget);
    expect(find.text('新增'), findsWidgets);
  });

  testWidgets('customers view hides creation for a selected customer grant', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(
          permissions: {
            'customer_write': _grant('selected', ['c1']),
          },
        ),
      ),
    );
    backend.on(
      'GET',
      '/business/customers',
      (_) => FakeResponse({'items': const [], 'total': 0}),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const BusinessWorkspacePage(initialView: 'customers'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新建客户'), findsNothing);
  });

  testWidgets('customers view shows creation for an all-customer write grant', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'customer_write': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/customers',
      (_) => FakeResponse({'items': const [], 'total': 0}),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const BusinessWorkspacePage(initialView: 'customers'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新建客户'), findsOneWidget);
  });

  testWidgets(
    'a stats-only permission opens the sole view without a navigation assertion',
    (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/business/permissions',
        (_) => FakeResponse(
          _permissions(permissions: {'employee_stats': _grant('all')}),
        ),
      );
      backend.on(
        'GET',
        '/business/candidates',
        (_) => FakeResponse({
          'items': [
            {'id': 'u1', 'displayName': '员工甲', 'departmentName': '部门'},
          ],
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
        accountEpoch: () => 1,
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(
          container,
          const BusinessWorkspacePage(initialView: 'stats'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('查询'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stats clear the old result when a re-query is forbidden', (
    tester,
  ) async {
    final backend = FakeBackend();
    var denied = false;
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'employee_stats': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/candidates',
      (_) => FakeResponse({
        'items': [
          {'id': 'u1', 'displayName': '员工甲', 'departmentName': '部门'},
        ],
      }),
    );
    backend.on('GET', '/business/employee-stats', (_) {
      if (denied) {
        return FakeResponse({
          'code': 'FORBIDDEN',
          'message': '当前账号无员工业务统计权限',
        }, status: 403);
      }
      return FakeResponse({
        'ownerCount': 7,
        'participantCount': 8,
        'total': 15,
        'items': [
          {
            'businessId': 'b1',
            'businessType': 'service',
            'businessDate': '2026-01-01',
            'contributionRole': 'owner',
            'summary': '会员服务 · 2026-01-01',
          },
        ],
      });
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const BusinessWorkspacePage(initialView: 'stats'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('查询'));
    await tester.pumpAndSettle();
    expect(find.text('7'), findsOneWidget);
    denied = true;
    await tester.tap(find.text('查询'));
    await tester.pumpAndSettle();
    expect(find.text('7'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'stats search historical employees and query the confirmed choice',
    (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/business/permissions',
        (_) => FakeResponse(
          _permissions(permissions: {'employee_stats': _grant('all')}),
        ),
      );
      backend.on('GET', '/business/candidates', (request) {
        expect(request.query['includeInactive'], 'true');
        return FakeResponse({
          'items': [
            {'id': 'active', 'displayName': '员工甲', 'departmentName': '故事部'},
            {'id': 'former', 'displayName': '历史员工乙'},
          ],
        });
      });
      backend.on(
        'GET',
        '/business/employee-stats',
        (_) => FakeResponse({'ownerCount': 1, 'total': 1, 'items': const []}),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
        accountEpoch: () => 1,
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(
          container,
          const BusinessWorkspacePage(initialView: 'stats'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('查询'));
      await tester.pumpAndSettle();
      expect(find.text('合计'), findsOneWidget);

      Future<void> pickFormerEmployee() async {
        await tester.tap(find.text('员工（含历史离职）'));
        await tester.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        await tester.enterText(
          find.descendant(of: dialog, matching: find.byType(TextField)),
          '员工乙',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('历史员工乙'));
        await tester.pumpAndSettle();
      }

      await pickFormerEmployee();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('员工甲 · 故事部'), findsOneWidget);
      expect(find.text('合计'), findsOneWidget);

      await pickFormerEmployee();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('历史员工乙'), findsOneWidget);
      expect(find.text('合计'), findsNothing);
      await tester.tap(find.text('查询'));
      await tester.pumpAndSettle();
      expect(
        backend
            .requestsFor('GET', '/business/employee-stats')
            .map((request) => request.query['employeeId']),
        ['active', 'former'],
      );
    },
  );

  testWidgets('employee grant detail returns one level and keeps the list open', (
    tester,
  ) async {
    final backend = FakeBackend();
    final pendingGrant = Completer<FakeResponse>();
    backend.on(
      'PUT',
      '/business/grants/u2/customer_read',
      (_) => pendingGrant.future,
    );
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(_permissions(founder: true)),
    );
    backend.on(
      'GET',
      '/business/customers',
      (_) => FakeResponse({'items': const [], 'total': 0}),
    );
    backend.on(
      'GET',
      '/business/grants',
      (_) => FakeResponse({
        'items': const [],
        'customers': const [],
        'employees': [
          {
            'id': 'u2',
            'displayName': '员工乙',
            'departmentName': '故事部',
            'teamName': '分镜组',
            'positionName': '动画师',
          },
        ],
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/business'),
              child: const Text('打开客户与业务'),
            ),
          ),
        ),
        GoRoute(
          path: '/business',
          builder: (context, state) => const BusinessWorkspacePage(),
        ),
        GoRoute(
          path: '/business/grants',
          builder: (context, state) =>
              const BusinessWorkspacePage(initialView: 'grants'),
          routes: [
            GoRoute(
              path: ':id',
              builder: (context, state) => BusinessWorkspacePage(
                initialView: 'grants',
                grantEmployeeId: state.pathParameters['id']!,
              ),
            ),
          ],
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
    await tester.tap(find.text('打开客户与业务'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('业务授权'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('故事部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分镜组'));
    await tester.pumpAndSettle();
    final positionPath = find.text('故事部 ▸ 分镜组 ▸ 动画师');
    expect(positionPath, findsOneWidget);

    await tester.tap(find.text('员工乙'));
    await tester.pumpAndSettle();
    expect(find.text('返回员工列表'), findsNothing);
    expect(positionPath, findsOneWidget);
    expect(find.text('客户读取'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(positionPath, findsOneWidget);
    expect(find.text('客户读取'), findsNothing);
    expect(find.text('打开客户与业务'), findsNothing);

    await tester.tap(find.text('员工乙'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户读取'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    expect(
      backend.requestsFor('PUT', '/business/grants/u2/customer_read'),
      hasLength(1),
    );
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    final reads = backend.requestsFor('GET', '/business/grants').length;
    pendingGrant.complete(FakeResponse({}));
    await tester.pumpAndSettle();
    expect(positionPath, findsOneWidget);
    expect(find.text('客户读取'), findsNothing);
    expect(backend.requestsFor('GET', '/business/grants'), hasLength(reads));
    expect(tester.takeException(), isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('打开客户与业务'), findsOneWidget);
  });

  testWidgets('a late stats response from the old account epoch is discarded', (
    tester,
  ) async {
    final backend = FakeBackend();
    var epoch = 1;
    var pending = false;
    final completer = Completer<FakeResponse>();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'employee_stats': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/candidates',
      (_) => FakeResponse({
        'items': [
          {'id': 'u1', 'displayName': '员工甲', 'departmentName': '部门'},
        ],
      }),
    );
    backend.on('GET', '/business/employee-stats', (_) async {
      if (pending) return completer.future;
      return FakeResponse({
        'ownerCount': 1,
        'participantCount': 0,
        'total': 1,
        'items': const [],
      });
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => epoch,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const BusinessWorkspacePage(initialView: 'stats'),
      ),
    );
    await tester.pumpAndSettle();
    pending = true;
    await tester.tap(find.text('查询'));
    await tester.pump();
    epoch = 2;
    container.invalidate(accountEpochProvider);
    completer.complete(
      FakeResponse({
        'ownerCount': 7,
        'participantCount': 8,
        'total': 15,
        'items': const [],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('7'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary detail renders only type, date and generated summary', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(
          permissions: {
            'business_write': _grant('all'),
            'employee_stats': _grant('all'),
          },
        ),
      ),
    );
    backend.on(
      'GET',
      '/business/business-records/b1',
      (_) => FakeResponse(_summaryRecord()),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const BusinessRecordPage(recordId: 'b1')),
    );
    await tester.pumpAndSettle();

    expect(find.text('沙龙 · 2026-01-02'), findsOneWidget);
    expect(find.text('类型'), findsOneWidget);
    expect(find.text('发生日期'), findsOneWidget);
    expect(find.textContaining('统计授权下仅显示'), findsOneWidget);
    expect(find.text('客户'), findsNothing);
    expect(find.text('参与人'), findsNothing);
    expect(find.text('主责'), findsNothing);
    expect(find.text('青禾文创'), findsNothing);
    expect(find.byTooltip('编辑业务'), findsNothing);
    expect(find.byTooltip('刷新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('full detail keeps title, status, customer and people entries', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'business_write': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/business-records/b1',
      (_) => FakeResponse(_fullRecord()),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const BusinessRecordPage(recordId: 'b1')),
    );
    await tester.pumpAndSettle();

    expect(find.text('双客户沙龙'), findsOneWidget);
    expect(find.text('待开展'), findsOneWidget);
    expect(find.text('客户'), findsOneWidget);
    expect(find.text('参与人'), findsOneWidget);
    expect(find.text('主责'), findsOneWidget);
    expect(find.text('青禾文创'), findsOneWidget);
    expect(find.text('远山学校'), findsOneWidget);
    expect(find.text('欧几里得'), findsOneWidget);
    expect(find.byTooltip('编辑业务'), findsOneWidget);
    expect(find.textContaining('统计授权下仅显示'), findsNothing);
  });

  testWidgets('a lowered authorization on refresh replaces the full detail', (
    tester,
  ) async {
    final backend = FakeBackend();
    var limited = false;
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'business_write': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/business-records/b1',
      (_) => FakeResponse(limited ? _summaryRecord() : _fullRecord()),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const BusinessRecordPage(recordId: 'b1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('双客户沙龙'), findsOneWidget);

    limited = true;
    await tester.tap(find.byTooltip('刷新'));
    await tester.pumpAndSettle();

    expect(find.text('双客户沙龙'), findsNothing);
    expect(find.text('青禾文创'), findsNothing);
    expect(find.text('沙龙 · 2026-01-02'), findsOneWidget);
    expect(find.byTooltip('编辑业务'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('returning from a stats entry keeps the statistics result', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(
        _permissions(permissions: {'employee_stats': _grant('all')}),
      ),
    );
    backend.on(
      'GET',
      '/business/candidates',
      (_) => FakeResponse({
        'items': [
          {'id': 'u1', 'displayName': '员工甲', 'departmentName': '部门'},
        ],
      }),
    );
    backend.on(
      'GET',
      '/business/employee-stats',
      (_) => FakeResponse({
        'ownerCount': 2,
        'participantCount': 3,
        'total': 5,
        'items': [
          {
            'businessId': 'b1',
            'businessType': 'salon',
            'businessDate': '2026-01-02',
            'contributionRole': 'owner',
            'summary': '沙龙 · 2026-01-02',
          },
        ],
      }),
    );
    backend.on(
      'GET',
      '/business/business-records/b1',
      (_) => FakeResponse(_summaryRecord()),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/business/stats',
      routes: [
        GoRoute(
          path: '/business/stats',
          builder: (context, state) =>
              const BusinessWorkspacePage(initialView: 'stats'),
        ),
        GoRoute(
          path: '/business/records/:id',
          builder: (context, state) =>
              BusinessRecordPage(recordId: state.pathParameters['id']!),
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

    await tester.tap(find.text('查询'));
    await tester.pumpAndSettle();
    expect(find.text('合计'), findsOneWidget);
    await tester.tap(find.text('沙龙 · 2026-01-02'));
    await tester.pumpAndSettle();
    expect(find.textContaining('统计授权下仅显示'), findsOneWidget);
    expect(find.text('客户'), findsNothing);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('合计'), findsOneWidget, reason: '返回后保留统计查询结果');
    expect(find.text('沙龙 · 2026-01-02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Map<String, Object?> _summaryRecord() => {
  'id': 'b1',
  'view': 'summary',
  'businessType': 'salon',
  'businessDate': '2026-01-02',
  'summary': '沙龙 · 2026-01-02',
};

Map<String, Object?> _fullRecord() => {
  'id': 'b1',
  'view': 'full',
  'title': '双客户沙龙',
  'businessType': 'salon',
  'businessDate': '2026-01-02',
  'status': 'pending',
  'ownerEmployeeId': 'u9',
  'ownerName': '苏格拉底',
  'rowVersion': 1,
  'customers': const [
    {'id': 'c1', 'name': '青禾文创', 'kind': 'company'},
    {'id': 'c2', 'name': '远山学校', 'kind': 'company'},
  ],
  'participants': const [
    {'id': 'u3', 'displayName': '欧几里得'},
  ],
};
