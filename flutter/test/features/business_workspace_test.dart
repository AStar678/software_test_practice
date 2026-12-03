import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/providers.dart';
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
      Future<void> pumpWith(bool visible) async {
        final backend = FakeBackend();
        backend.on(
          'GET',
          '/business/permissions',
          (_) => FakeResponse(_permissions(entryVisible: visible)),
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
      expect(find.text('客户与业务'), findsOneWidget);
      expect(find.text('公司标签'), findsNothing);
      expect(find.text('通知中心'), findsOneWidget);
    },
  );

  testWidgets('Me hides the workspace with no module authority', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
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
    expect(find.text('客户与业务'), findsNothing);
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
}
