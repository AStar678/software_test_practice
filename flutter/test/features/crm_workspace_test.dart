import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pandora_employee/core/company/company_date.dart';
import 'package:pandora_employee/core/company/workspace_clock.dart';
import 'package:pandora_employee/core/providers.dart';
import 'package:pandora_employee/core/router/app_router.dart';
import 'package:pandora_employee/core/session/credential_store.dart';
import 'package:pandora_employee/core/session/session_manager.dart';
import 'package:pandora_employee/core/widgets/state_views.dart';
import 'package:pandora_employee/features/crm/crm_customer_page.dart';
import 'package:pandora_employee/features/crm/crm_source_pages.dart';
import 'package:pandora_employee/features/crm/crm_follow_up_page.dart';
import 'package:pandora_employee/features/crm/crm_task_pages.dart';
import 'package:pandora_employee/features/crm/crm_grants_page.dart';
import 'package:pandora_employee/features/crm/crm_providers.dart';
import 'package:pandora_employee/features/crm/crm_workspace_page.dart';
import 'package:pandora_employee/features/tasks/presentation/task_detail_page.dart';

import '../support/test_harness.dart';

Map<String, Object?> secondaryAccess(List<String> categories, {String? expiry}) => {
  'entryVisible': true,
  'customerScope': {'all': false, 'customerIds': ['c1']},
  'grants': [
    {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
    for (final category in categories) {
      'category': category, 'action': 'read', 'collection': true, 'customerId': 'c1',
      'expiresAt': expiry,
    },
  ],
  if (expiry != null) ...{
    'serverNow': '2026-12-10T08:00:00Z',
    'nextGrantExpiry': expiry,
  },
};

void main() {
  test('retired CRM report path is absent and ordinary Statistics matches', () {
    final user = employeeUser();
    final session = SessionManager(api: FakeAuthGateway(user),
      store: MemoryCredentialStore(), clock: WorkspaceClock());
    addTearDown(session.dispose);
    final container = buildTestContainer(backend: FakeBackend(), user: user,
      accountEpoch: () => 1, sessionManager: session);
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    addTearDown(router.dispose);
    expect(router.configuration.findMatch(Uri.parse('/business/stats')).isError, isTrue);
    expect(router.configuration.findMatch(Uri.parse(AppRoutes.businessRecords)).isError, isTrue);
    expect(router.configuration.findMatch(Uri.parse(AppRoutes.stats)).isError, isFalse);
  });

  testWidgets('source record renders readable labels and fields', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true,
      'customerScope': {'all': true},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        {'category': 'source', 'action': 'read', 'collection': true,
          'sourceKey': 'store', 'customerId': 'c1'},
      ],
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '客户甲',
      'sources': [{
        'sourceKey': 'store', 'name': '商城',
        'fieldLabels': {'goods_info': '商品信息', 'pay_status': '支付状态', 'address': '收货地址',
          'ordered_at': '下单时间'},
        'details': [{
          'id': 'order1', 'fields': {'goods_info': '商品甲', 'pay_status': '已支付',
            'address': '旧收货地址', 'ordered_at': '2026-12-10T02:00:00Z'},
        }],
      }],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmSourceRecordPage(customerId: 'c1', sourceKey: 'store', recordId: 'order1')));
    await tester.pumpAndSettle();
    expect(find.text('商品信息'), findsOneWidget);
    expect(find.text('支付状态'), findsOneWidget);
    expect(find.text('收货地址'), findsOneWidget);
    expect(find.text('商品甲'), findsOneWidget);
    expect(find.text('已支付'), findsOneWidget);
    expect(find.text('旧收货地址'), findsOneWidget);
    expect(find.text('2026-12-10 10:00'), findsOneWidget);
  });

  testWidgets('source records use ordinal rows and preserve membership and legacy fields', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true, 'founder': true}));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'sources': [
        {'sourceKey': 'store', 'name': '商城', 'summary': {'member_expiry': '2027-12-31'}},
        {'sourceKey': 'history', 'name': '历史资料',
          'fieldLabels': {'benefit_name': '权益名称', 'col_order': '订单编号'},
          'details': [
            {'id': 'first', 'fields': {'goods_info': '订单甲', 'col_order': 'ORD-1001'}},
            {'id': 'second', 'detailKey': 'file_internal', 'fields': {'goods_info': '订单乙'}},
          ],
          'memberships': [
            {'id': 'm1', 'fields': {'membership_type': '年卡'},
              'benefits': [
                {'fields': {'benefit_name': '体验权益'}, 'fulfillments': [
                  {'fields': {'fulfillment_occurred_on': '2026-12-01'}},
                ]},
              ]},
          ],
          'legacyHistory': [
            {'id': 'b1', 'title': '创作沙龙', 'status': 'happened',
              'contributions': [{'role': 'owner', 'employeeName': '员工甲'}]},
          ],
        },
      ],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    final router = GoRouter(initialLocation: '/business/customers/c1/sources/history', routes: [
      GoRoute(path: AppRoutes.businessCustomerSourcePattern, builder: (_, state) =>
        CrmSourceListPage(customerId: 'c1', sourceKey: state.pathParameters['sourceKey']!)),
      GoRoute(path: AppRoutes.businessCustomerSourceRecordPattern, builder: (_, state) =>
        CrmSourceRecordPage(customerId: 'c1', sourceKey: state.pathParameters['sourceKey']!,
          recordId: state.pathParameters['recordId']!)),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container,
      child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    expect(find.text('订单甲'), findsNothing);
    expect(find.text('ORD-1001'), findsNothing);
    expect(find.text('创作沙龙'), findsNothing);
    for (final (ordinal, fields) in [
      (1, ['订单甲', '订单编号', 'ORD-1001']), (2, ['订单乙']), (3, ['年卡', '体验权益', '2026-12-01']),
      (4, ['创作沙龙', '已发生', '员工甲']),
    ]) {
      await tester.tap(find.text('记录 $ordinal'));
      await tester.pumpAndSettle();
      for (final value in fields) {
        expect(find.text(value), findsOneWidget);
      }
      expect(find.text('file_internal'), findsNothing);
      if (ordinal == 2) expect(find.text('订单编号'), findsNothing);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('记录 $ordinal'), findsOneWidget);
    }
    router.go('/business/customers/c1/sources/store');
    await tester.pumpAndSettle();
    await tester.tap(find.text('记录 1'));
    await tester.pumpAndSettle();
    expect(find.text('2027-12-31'), findsOneWidget);
    expect(find.text('会员类型'), findsNothing);
  });

  testWidgets('a mounted task drops its customer projection and retains task controls', (tester) async {
    final backend = FakeBackend();
    var linked = true;
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true}));
    backend.on('GET', '/tasks/t1', (_) => FakeResponse({
      'id': 't1', 'title': '普通任务', 'published': true, 'executionState': 'doing',
      'editableFields': ['title'], 'assigneeIds': ['u1'],
      if (linked) 'customer': {'id': 'c1', 'name': '关联客户甲'},
    }));
    backend.on('GET', '/tasks/t1/comments', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const TaskDetailPage(taskId: 't1')));
    await tester.pumpAndSettle();
    expect(find.text('关联客户甲'), findsOneWidget);
    linked = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('关联客户甲'), findsNothing);
    expect(find.text('普通任务'), findsOneWidget);
    expect(find.text('编辑任务'), findsOneWidget);
  });

  testWidgets('background permission refresh keeps the linked customer on the task detail', (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse task() => FakeResponse({
      'id': 't1', 'title': '普通任务', 'published': true, 'executionState': 'doing',
      'editableFields': ['title'], 'assigneeIds': ['u1'],
      'customer': {'id': 'c1', 'name': '关联客户甲'},
    });
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true}));
    backend.on('GET', '/tasks/t1', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return task();
    });
    backend.on('GET', '/tasks/t1/comments', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const TaskDetailPage(taskId: 't1')));
    await tester.pumpAndSettle();
    expect(find.text('关联客户甲'), findsOneWidget);
    // 5 秒权限轮询会重取一次客户关联；网络未返回前不能把关联客户整块撤掉。
    hold = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('普通任务'), findsOneWidget);
    expect(find.text('关联客户甲'), findsOneWidget);
    gate.complete(task());
    await tester.pumpAndSettle();
    expect(find.text('关联客户甲'), findsOneWidget);
  });

  testWidgets('active filter is sent to the server without per-customer task requests', (tester) async {
    final backend = FakeBackend();
    final user = employeeUser();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'customerScope': {'all': true}, 'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'allCustomers': true},
      ],
    }));
    backend.on('GET', '/crm/customers', (request) => FakeResponse({
      'items': request.query['active'] == 'true'
          ? [{'id': 'c2', 'name': '活跃客户'}]
          : [{'id': 'c1', 'name': '普通客户'}, {'id': 'c2', 'name': '活跃客户'}],
    }));
    final container = buildTestContainer(backend: backend, user: user);
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('活跃中'), findsOneWidget);
    expect(find.text('我的待跟进'), findsNothing);
    await tester.tap(find.text('活跃中'));
    await tester.pumpAndSettle();
    expect(find.text('普通客户'), findsNothing);
    expect(find.text('活跃客户'), findsOneWidget);
    expect(backend.requestsFor('GET', '/crm/customers')
        .last.query['active'], 'true');
    expect(backend.requests.where((request) =>
        request.path.contains('/tasks')).isEmpty, isTrue);
  });

  testWidgets('customer detail shows four sections and one task preview', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        {'category': 'contact', 'action': 'read', 'collection': true, 'customerId': 'c1'},
        {'category': 'source', 'action': 'read', 'collection': true,
          'sourceKey': 'store', 'customerId': 'c1'},
        {'category': 'customer_task', 'action': 'read', 'collection': true, 'customerId': 'c1'},
        {'category': 'follow_up', 'action': 'read', 'collection': true, 'customerId': 'c1'},
      ],
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '青禾文创', 'kind': 'company',
      'contacts': [{'id': 'co1', 'name': '王老师', 'phone': '13800000000'}],
      'sources': [{'sourceKey': 'store', 'name': '商城',
        'fieldLabels': {'member_expiry': '会员到期日'},
        'details': [{'id': 'o1', 'fields': {'member_expiry': '2027-01-01'}}]}],
      'taskReadable': true,
      'tasks': [{'taskId': 't1', 'title': '跟进订单', 'executionState': 'doing'}],
      'followUpReadable': true,
      'followUps': [{'body': '首次跟进', 'authorName': '亚里士多德', 'createdAt': '2026-12-10'}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('基础信息'), findsOneWidget);
    expect(find.text('额外信息'), findsOneWidget);
    expect(find.text('任务'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('跟进订单'), 400);
    expect(find.text('跟进订单'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('跟进日志'), 400);
    expect(find.text('跟进日志'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('首次跟进'), 400);
    expect(find.text('首次跟进'), findsOneWidget);
    expect(find.text('商城'), findsOneWidget);
    expect(find.text('王老师'), findsOneWidget);
    expect(find.text('会员到期日'), findsNothing);
  });

  testWidgets('revoked authority hides a late customer response', (tester) async {
    final backend = FakeBackend();
    final lateCustomer = Completer<FakeResponse>();
    var authorized = true;
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': authorized, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': authorized ? ['c1'] : []},
      'grants': authorized
          ? [{'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'}]
          : [],
    }));
    backend.on('GET', '/crm/customers/c1', (_) => lateCustomer.future);
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmCustomerPage(customerId: 'c1')));
    await tester.pump();
    authorized = false;
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    lateCustomer.complete(FakeResponse({'id': 'c1', 'name': '已撤权客户'}));
    await tester.pumpAndSettle();
    expect(find.text('已撤权客户'), findsNothing);
    expect(find.text('当前账号无权访问客户管理'), findsOneWidget);
  });

  testWidgets('known grant expiry clears the module at its deadline', (tester) async {
    final backend = FakeBackend();
    var authorized = true;
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': authorized, 'founder': false,
      'customerScope': {'all': false, 'customerIds': authorized ? ['c1'] : []},
      'serverNow': '2026-12-10T08:00:00Z',
      'nextGrantExpiry': authorized ? '2026-12-10T08:00:01Z' : null,
    }));
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户管理'), findsOneWidget);
    authorized = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('当前账号无权访问此页面'), findsOneWidget);
  });

  testWidgets('customer list drops only expired names during summary refresh', (tester) async {
    final backend = FakeBackend();
    final refreshed = Completer<FakeResponse>();
    final reloaded = Completer<FakeResponse>();
    var refreshing = false;
    final initial = {
      'entryVisible': true,
      'customerScope': {'all': false, 'customerIds': ['c1', 'c2']},
      'serverNow': '2026-12-10T08:00:00Z',
      'nextGrantExpiry': '2026-12-10T08:00:01Z',
      'grants': [
        for (final (id, expiry) in [('c1', '01'), ('c2', '30')])
          {'category': 'profile', 'action': 'read', 'fieldKey': 'name',
            'customerId': id, 'expiresAt': '2026-12-10T08:00:${expiry}Z'},
      ],
    };
    backend.on('GET', '/crm/summary', (_) =>
      refreshing ? refreshed.future : FakeResponse(initial));
    final oldPage = {'items': [
      {'id': 'c1', 'name': '限时客户'}, {'id': 'c2', 'name': '仍可见客户'},
    ]};
    backend.on('GET', '/crm/customers', (_) =>
      refreshing ? reloaded.future : FakeResponse(oldPage));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('限时客户'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '限时客户'), findsOneWidget);
    refreshing = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('限时客户'), findsNothing);
    expect(find.widgetWithText(ListTile, '限时客户'), findsNothing);
    expect(find.widgetWithText(ListTile, '仍可见客户'), findsOneWidget);
    reloaded.complete(FakeResponse(oldPage));
    await tester.pumpAndSettle();
    expect(find.text('限时客户'), findsNothing);
    expect(find.text('仍可见客户'), findsOneWidget);
    refreshed.complete(FakeResponse({
      ...initial,
      'serverNow': '2026-12-10T08:00:01Z',
      'nextGrantExpiry': null,
      'customerScope': {'all': false, 'customerIds': ['c2']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c2'},
      ],
    }));
    await tester.pumpAndSettle();
    expect(find.text('限时客户'), findsNothing);
    expect(find.text('仍可见客户'), findsOneWidget);
  });

  testWidgets('contact search drops stale matches when phone read is revoked', (tester) async {
    final backend = FakeBackend();
    final staleSearch = Completer<FakeResponse>();
    final recheckedSearch = Completer<FakeResponse>();
    const phone = '13800009901';
    var phoneReadable = true;
    var phoneSearches = 0;
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      ...secondaryAccess([]),
      'grants': [
        for (final field in ['name', if (phoneReadable) 'phone'])
          {'category': 'profile', 'action': 'read', 'fieldKey': field, 'customerId': 'c1'},
      ],
    }));
    FakeResponse linzhou() => FakeResponse({
      'items': [{'id': 'c1', 'name': '林舟'}],
    });
    backend.on('GET', '/crm/customers', (request) {
      if (request.query['q'] != phone) return linzhou();
      phoneSearches++;
      if (!phoneReadable) return recheckedSearch.future;
      return phoneSearches == 1 ? linzhou() : staleSearch.future;
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), phone);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('林舟'), findsOneWidget);

    unawaited(tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(phoneSearches, 2);
    expect(find.text('林舟'), findsOneWidget);

    phoneReadable = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('林舟'), findsNothing);
    expect(phoneSearches, 3);
    expect(find.text(phone), findsOneWidget);
    staleSearch.complete(linzhou());
    await tester.pump();
    expect(find.text('林舟'), findsNothing);
    recheckedSearch.complete(FakeResponse({'items': []}));
    await tester.pumpAndSettle();
    expect(find.text('暂无可见客户'), findsOneWidget);

    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(find.text('林舟'), findsOneWidget);
  });

  testWidgets('contact choice and readable fields survive a projection refresh', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        {'category': 'contact', 'action': 'read', 'collection': true, 'customerId': 'c1'},
      ],
    }));
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse detail() => FakeResponse({
      'id': 'c1', 'name': '青禾文创', 'kind': 'company', 'rowVersion': 1,
      'contacts': [{'id': 'co1', 'name': '王老师', 'title': '采购', 'phone': '13800000000'}],
      'sources': [],
    });
    backend.on('GET', '/crm/customers/c1', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return detail();
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('王老师'), findsOneWidget);
    expect(find.text('13800000000'), findsOneWidget);
    expect(find.text('采购'), findsNothing);
    // 后台权限轮询重取投影期间保留已选联系人和可读内容。
    hold = true;
    container.invalidate(crmCustomerProvider('c1'));
    await tester.pump();
    expect(find.text('13800000000'), findsOneWidget);
    gate.complete(detail());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('13800000000'), findsOneWidget);
    expect(find.text('王老师'), findsOneWidget);
  });

  testWidgets('background permission refresh keeps the customer detail on screen', (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse summary() => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        {'category': 'contact', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
      ],
    });
    backend.on('GET', '/crm/summary', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return summary();
    });
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '青禾文创', 'rowVersion': 1,
      'contacts': [{'id': 'co1', 'name': '王老师', 'phone': '13800000000'}],
      'sources': [],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('王老师'), findsOneWidget);
    hold = true;
    container.invalidate(crmSummaryProvider);
    await tester.pump();
    expect(find.byType(LoadingView), findsNothing);
    expect(find.text('王老师'), findsOneWidget);
    gate.complete(summary());
    await tester.pumpAndSettle();
    expect(find.text('王老师'), findsOneWidget);
  });

  testWidgets('background permission refresh keeps the customer list on screen', (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse summary() => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': true}, 'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'allCustomers': true},
      ],
    });
    backend.on('GET', '/crm/summary', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return summary();
    });
    backend.on('GET', '/crm/customers', (_) => FakeResponse({
      'items': [{'id': 'c1', 'name': '客户甲'}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户甲'), findsOneWidget);
    hold = true;
    container.invalidate(crmSummaryProvider);
    await tester.pump();
    expect(find.byType(LoadingView), findsNothing);
    expect(find.text('客户甲'), findsOneWidget);
    gate.complete(summary());
    await tester.pumpAndSettle();
    expect(find.text('客户甲'), findsOneWidget);
  });

  testWidgets('follow-up page renders a timeline with author and body', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess(['follow_up'])));
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) => FakeResponse({
      'items': [
        {'id': 'f2', 'body': '第二次跟进', 'authorName': '亚里士多德', 'createdAt': '2026-12-11'},
        {'id': 'f1', 'body': '首次跟进', 'authorName': '苏景昕', 'createdAt': '2026-12-10'},
      ],
      'total': 2,
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmFollowUpsPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('第二次跟进'), findsOneWidget);
    expect(find.text('首次跟进'), findsOneWidget);
    expect(find.text('亚里士多德'), findsOneWidget);
  });

  testWidgets('timeline append refreshes the newest entry and reports success', (tester) async {
    final backend = FakeBackend();
    final access = secondaryAccess(['follow_up']);
    (access['grants'] as List).add({
      'category': 'follow_up', 'action': 'create', 'collection': true, 'customerId': 'c1',
    });
    final rows = [
      for (var i = 6; i > 0; i--)
        {'body': '既有跟进 $i', 'authorName': '员工甲', 'createdAt': '2026-12-10'},
    ];
    backend.on('GET', '/crm/summary', (_) => FakeResponse(access));
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) => FakeResponse({
      'items': rows, 'total': rows.length,
    }));
    backend.on('POST', '/crm/customers/c1/follow-ups', (request) {
      rows.insert(0, {
        'body': request.jsonBody['body']! as String,
        'authorName': '亚里士多德', 'createdAt': '2026-12-11T00:00:00Z',
      });
      return FakeResponse({'created': true});
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmFollowUpsPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('新增跟进日志'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新增的跟进记录');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('跟进日志已保存'), findsOneWidget);
    expect(find.text('亚里士多德'), findsOneWidget);
    expect(find.text('2026-12-11 08:00'), findsOneWidget);
    expect(tester.getTopLeft(find.text('新增的跟进记录')).dy,
      lessThan(tester.getTopLeft(find.text('既有跟进 6')).dy));
  });

  testWidgets('known expiry clears timeline while the summary refresh is in flight', (tester) async {
    final backend = FakeBackend();
    final refreshed = Completer<FakeResponse>();
    var refreshing = false;
    backend.on('GET', '/crm/summary', (_) => refreshing
      ? refreshed.future
      : FakeResponse(secondaryAccess(['follow_up'], expiry: '2026-12-10T08:00:01Z')));
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) => FakeResponse({
      'items': [{'body': '限时可见的日志'}], 'total': 1,
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmFollowUpsPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('限时可见的日志'), findsOneWidget);
    refreshing = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('限时可见的日志'), findsNothing);
    refreshed.complete(FakeResponse(secondaryAccess([])));
    await tester.pumpAndSettle();
    expect(find.text('当前账号无权查看'), findsOneWidget);
  });

  testWidgets('customer task page shows completed tasks under the dedicated route', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess(['customer_task'])));
    backend.on('GET', '/crm/customers/c1/tasks', (request) => FakeResponse(request.query['offset'].toString() == '50'
      ? {'items': [{'taskId': 't3', 'title': '下一页任务', 'executionState': 'done'}]}
      : {
      'items': [
        {'taskId': 't1', 'title': '已完成任务', 'executionState': 'done', 'done': true},
        {'taskId': 't2', 'title': '进行中任务', 'executionState': 'doing'},
      ],
      'total': 2,
      'nextOffset': 50,
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerTasksPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('已完成任务'), findsOneWidget);
    expect(find.text('进行中任务'), findsOneWidget);
    expect(find.text('已完成'), findsWidgets);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('下一页任务'), findsOneWidget);
  });

  testWidgets('completed tasks remain reachable beyond 200 results', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess(['customer_task'])));
    backend.on('GET', '/crm/customers/c1/tasks', (request) {
      if (request.query['status'] != 'done') return FakeResponse({'items': []});
      final offset = int.parse(request.query['offset'].toString());
      final end = (offset + 50).clamp(0, 201);
      return FakeResponse({
        'items': [for (var i = offset; i < end; i++)
          {'taskId': 't$i', 'title': '客户任务编号 ${i + 1}', 'executionState': 'done'}],
        'nextOffset': end < 201 ? end : null,
      });
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerTasksPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '已完成'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.scrollUntilVisible(find.text('加载更多'), 400,
        scrollable: find.byType(Scrollable));
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.text('客户任务编号 201'), 400,
      scrollable: find.byType(Scrollable));
    expect(find.text('客户任务编号 201'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('a late task response stays hidden after partial revocation', (tester) async {
    final backend = FakeBackend();
    var categories = ['customer_task', 'follow_up'];
    final task = Completer<FakeResponse>();
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess(categories)));
    backend.on('GET', '/crm/customers/c1/tasks/t1', (_) => task.future);
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) => FakeResponse({
      'items': [{'body': '仍可查看的日志'}], 'total': 1,
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const Column(children: [
      Expanded(child: CrmCustomerTaskDetailPage(customerId: 'c1', taskId: 't1')),
      Expanded(child: CrmFollowUpsPage(customerId: 'c1')),
    ])));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('仍可查看的日志'), findsOneWidget);
    categories = ['follow_up'];
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    task.complete(FakeResponse({'title': '已失权的客户任务'}));
    await tester.pumpAndSettle();
    expect(find.text('已失权的客户任务'), findsNothing);
    expect(find.text('当前账号无权查看'), findsOneWidget);
    expect(find.text('仍可查看的日志'), findsOneWidget);
  });

  testWidgets('task detail displays published body and assignee names', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess(['customer_task'])));
    backend.on('GET', '/crm/customers/c1/tasks/t1', (_) => FakeResponse({
      'title': '交付画册', 'description': '检查印刷样张', 'executionState': 'done',
      'priority': 'high', 'allDay': false,
      'startAt': '2026-12-11T00:00:00Z', 'dueAt': '2026-12-11T02:00:00Z',
      'assigneeNames': ['苏景昕', '亚里士多德'], 'assigneeIds': ['internal-1', 'internal-2'],
    }));
    var epoch = 1;
    final container = buildTestContainer(backend: backend, user: employeeUser(),
      accountEpoch: () => epoch);
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
      const CrmCustomerTaskDetailPage(customerId: 'c1', taskId: 't1')));
    await tester.pumpAndSettle();
    expect(find.text('检查印刷样张'), findsOneWidget);
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('2026-12-11 10:00'), findsOneWidget);
    expect(find.text('2026-12-11 08:00–10:00'), findsOneWidget);
    expect(find.text('1. 苏景昕\n2. 亚里士多德'), findsOneWidget);
    expect(find.textContaining('internal-'), findsNothing);
    expect(find.text('编辑任务'), findsNothing);
    expect(find.text('删除任务'), findsNothing);
    epoch++;
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess([])));
    container.invalidate(accountEpochProvider);
    await tester.pumpAndSettle();
    expect(find.text('检查印刷样张'), findsNothing);
  });

  testWidgets('grant home separates giving grants from current grants', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true, 'founder': true}));
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('给予授权'), findsOneWidget);
    expect(find.text('当前生效授权'), findsOneWidget);
  });

  testWidgets('grant flow keeps employee and customer choices across steps', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': [
      {'id': 'c1', 'name': '青禾文创', 'kind': 'company', 'phone': '01012345678'},
      {'id': 'c2', 'name': '青禾文创', 'kind': 'company', 'phone': '01087654321'},
    ]}));
    backend.on('GET', '/crm/grants', (_) => FakeResponse({
      'employees': [
        {'id': 'u1', 'displayName': '亚里士多德', 'departmentName': '制作部', 'teamName': '原画组'},
      ],
      'customers': [{'id': 'c1', 'name': '青禾文创', 'kind': 'company'}],
      'sources': [], 'profileFields': [
        {'key': 'name', 'label': '客户名称'},
      ], 'contactFields': [], 'items': [],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView()));
    await tester.pumpAndSettle();
    expect(find.text('搜索员工'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '亚里');
    await tester.pumpAndSettle();
    await tester.tap(find.text('亚里士多德'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('搜索客户'), findsOneWidget);
    await tester.tap(find.textContaining('01012345678'));
    await tester.pumpAndSettle();
    expect(find.text('授权项'), findsOneWidget);
    expect(find.textContaining('亚里士多德'), findsWidgets);
    expect(find.textContaining('青禾文创'), findsWidgets);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(find.ancestor(of: find.textContaining('01012345678'),
      matching: find.byType(ListTile))).selected, isTrue);
  });

  testWidgets('grant pickers submit and display company time as UTC instants', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': [
      {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
    ]}));
    backend.on('GET', '/crm/grants', (_) => FakeResponse({
      'employees': [{'id': 'u1', 'displayName': '员工甲'}],
      'customers': [{'id': 'c1', 'name': '客户甲', 'kind': 'company'}],
      'sources': [{'key': 'store', 'name': '商城',
        'fields': [{'key': 'paid_amount', 'label': '实付金额'}]}],
    }));
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true, 'founder': true}));
    backend.on('PUT', '/crm/grants', (_) => FakeResponse({}));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '员工');
    await tester.pumpAndSettle();
    await tester.tap(find.text('员工甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户甲'));
    await tester.pumpAndSettle();
    Future<void> select(int index, String value) async {
      final field = find.byType(DropdownButtonFormField<String>).at(index);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }
    await select(0, '信息来源');
    await select(1, '商城');
    await select(2, '实付金额');
    await tester.ensureVisible(find.text('同时授予客户名称查看权'));
    await tester.tap(find.text('同时授予客户名称查看权'));
    await tester.pumpAndSettle();
    final zone = container.read(companyTimeZoneProvider);
    final start = zone.dateOf(DateTime.now()).addDays(2);
    final end = start.addDays(7);
    Future<DateTime> choose(int index, CompanyDate day) async {
      await tester.ensureVisible(find.text('选择').at(index));
      await tester.tap(find.text('选择').at(index));
      await tester.pumpAndSettle();
      tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
        .onDateChanged(DateTime(day.year, day.month, day.day));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final time = tester.widget<TimePickerDialog>(find.byType(TimePickerDialog)).initialTime;
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      return zone.at(day, hour: time.hour, minute: time.minute).toUtc();
    }
    final from = await choose(0, start);
    await choose(1, start.addDays(-1));
    await tester.ensureVisible(find.text('保存授权'));
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    expect(backend.requestsFor('PUT', '/crm/grants'), isEmpty);
    final until = await choose(1, end);
    expect(find.text(zone.formatDateTime(from)), findsOneWidget);
    expect(find.text(zone.formatDateTime(until)), findsOneWidget);
    await tester.ensureVisible(find.text('保存授权'));
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    final payload = backend.requestsFor('PUT', '/crm/grants').single.jsonBody;
    final grants = payload['grants']! as List;
    expect(grants.map((grant) => grant['fieldKey']), ['name', 'paid_amount']);
    for (final grant in grants) {
      expect(grant['effectiveFrom'], from.toIso8601String());
      expect(grant['expiresAt'], until.toIso8601String());
    }
  });

  testWidgets('mounted active grants show custom labels and clear expired entries', (tester) async {
    final backend = FakeBackend();
    var refresh = false;
    final updated = Completer<FakeResponse>();
    backend.on('GET', '/crm/grants', (_) => refresh ? updated.future : FakeResponse({
      'serverNow': '2026-12-10T08:00:00Z',
      'sources': [{'key': 'store', 'name': '商城',
        'fields': [{'key': 'col_abc123', 'label': '实付金额'}]}],
      'items': [{'id': 'g1', 'employeeName': '员工甲', 'customerName': '客户甲',
        'category': 'source', 'sourceKey': 'store', 'fieldKey': 'col_abc123',
        'active': true, 'action': 'read', 'effectiveFrom': '2026-12-10T07:00:00Z',
        'expiresAt': '2026-12-10T08:00:01Z'}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView(current: true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('实付金额'), findsOneWidget);
    expect(find.textContaining('col_abc123'), findsNothing);
    final zone = container.read(companyTimeZoneProvider);
    expect(find.textContaining(zone.formatDateTime(DateTime.utc(2026, 12, 10, 7))), findsOneWidget);
    refresh = true;
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('实付金额'), findsNothing);
    updated.complete(FakeResponse({'items': []}));
    await tester.pumpAndSettle();
    expect(find.text('暂无当前生效授权'), findsOneWidget);
  });

  testWidgets('current grants remove a dependent after its name grant is revoked', (tester) async {
    final backend = FakeBackend();
    var revoked = false;
    backend.on('GET', '/crm/grants', (request) {
      expect(request.query['activeOnly'], 'true');
      return FakeResponse({
        'profileFields': [{'key': 'name', 'label': '客户名称'}],
        'contactFields': [{'key': 'phone', 'label': '联系电话'}],
        'items': revoked ? [] : [
          for (final (id, category, field) in [('g1', 'profile', 'name'), ('g2', 'contact', 'phone')])
            {'id': id, 'employeeName': '员工甲', 'customerName': '客户甲',
              'category': category, 'fieldKey': field, 'active': true, 'action': 'read'},
        ],
      });
    });
    backend.on('DELETE', '/crm/grants/g1', (_) {
      revoked = true;
      return FakeResponse({'revoked': true});
    });
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView(current: true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('联系电话'), findsOneWidget);
    await tester.tap(find.byTooltip('撤销').first);
    await tester.pumpAndSettle();
    expect(revoked, isTrue);
    expect(find.textContaining('联系电话'), findsNothing);
    expect(find.text('暂无当前生效授权'), findsOneWidget);
  });


  testWidgets('customer home keeps create in the title bar and grant actions in More', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': true,
    }));
    backend.on('GET', '/crm/customers', (_) => FakeResponse({
      'items': [
        {'id': 'c1', 'name': '客户甲', 'kind': 'company',
          'phone': '13800000000', 'email': 'customer@example.test'},
      ],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('新建客户'), findsOneWidget);
    expect(find.byTooltip('更多'), findsOneWidget);
    expect(find.text('给予授权'), findsNothing);
    expect(find.text('当前生效授权'), findsNothing);
    expect(find.text('刷新'), findsNothing);
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsOneWidget);
    expect(tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
        .expandedInsets, EdgeInsets.zero);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('活跃中'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('客户甲 · 企业客户'), findsOneWidget);
    expect(find.text('13800000000'), findsNothing);
    expect(find.text('customer@example.test'), findsNothing);

    await tester.enterText(find.byType(TextField), '客户');
    await tester.pump();
    expect(find.byTooltip('清除'), findsOneWidget);
    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, isEmpty);

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('给予授权'), findsOneWidget);
    expect(find.text('当前生效授权'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);
  });

  for (final (field, label, value, hiddenLabel) in [
    ('phone', '电话', '13800009901', '邮箱'),
    ('email', '邮箱', null, '电话'),
  ]) {
    testWidgets('authorized profile $field renders without customer kind', (tester) async {
      final backend = FakeBackend();
      backend.on('GET', '/crm/summary', (_) => FakeResponse({
        ...secondaryAccess([]),
        'grants': [
          for (final key in ['name', field])
            {'category': 'profile', 'action': 'read', 'fieldKey': key, 'customerId': 'c1'},
        ],
      }));
      backend.on('GET', '/crm/customers/c1', (_) =>
        FakeResponse({'id': 'c1', 'name': '林舟', field: value}));
      final container = buildTestContainer(backend: backend, user: employeeUser());
      addTearDown(container.dispose);
      await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text(value ?? '未设置'), findsOneWidget);
      expect(find.text('客户类型'), findsNothing);
      expect(find.text(hiddenLabel), findsNothing);
    });
  }

  testWidgets('name plus follow-up read hides unapproved fields and sections', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false,
      'customerScope': {'all': false, 'customerIds': ['c1']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        {'category': 'follow_up', 'action': 'read', 'collection': true, 'customerId': 'c1'},
      ],
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '林舟', 'kind': 'personal',
      'phone': '13800009901', 'email': 'linzhou@example.test',
      'profileSource': '演示来源', 'remarks': '演示备注',
      'createdAt': '2026-12-10T00:00:00Z', 'serviceNeed': '历史服务需求',
      'contacts': [], 'taskReadable': true,
      'tasks': [{'taskId': 't1', 'title': '隐藏的任务', 'executionState': 'doing'}],
      'sources': [{'sourceKey': 'store', 'name': '商城',
        'details': [{'id': 'd1', 'fields': {'goods_info': '隐藏商品'}}]}],
      'followUpReadable': true, 'followUps': [],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('林舟'), findsWidgets);
    expect(find.text('客户类型'), findsNothing);
    expect(find.text('创建时间'), findsNothing);
    expect(find.text('电话'), findsNothing);
    expect(find.text('邮箱'), findsNothing);
    expect(find.text('额外信息'), findsNothing);
    expect(find.text('任务'), findsNothing);
    expect(find.text('隐藏的任务'), findsNothing);
    expect(find.text('商城'), findsNothing);
    expect(find.text('隐藏商品'), findsNothing);
    expect(find.text('服务需求'), findsNothing);
    await tester.scrollUntilVisible(find.text('暂无跟进日志'), 400);
    expect(find.text('跟进日志'), findsOneWidget);
    expect(find.text('暂无跟进日志'), findsOneWidget);
  });

  testWidgets('authorized empty fields show not set and timestamps use company time', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': true,
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '林舟', 'kind': 'personal',
      'phone': null, 'email': '', 'profileSource': null, 'remarks': '',
      'createdAt': '2026-12-10T00:00:00Z', 'serviceNeed': '历史服务需求',
      'contacts': [], 'sources': [],
      'taskReadable': true,
      'tasks': [{'taskId': 't1', 'title': '回访', 'executionState': 'doing',
        'dueAt': '2026-12-11T02:00:00Z'}],
      'followUpReadable': true,
      'followUps': [{'body': '日志一', 'authorName': '员工甲',
        'createdAt': '2026-12-10T01:30:00Z'}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    final zone = container.read(companyTimeZoneProvider);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('未设置'), findsWidgets);
    expect(find.text('电话'), findsWidgets);
    expect(find.text('来源'), findsOneWidget);
    expect(find.text('备注'), findsOneWidget);
    expect(find.text(zone.formatDateTime(DateTime.utc(2026, 12, 10))), findsOneWidget);
    await tester.scrollUntilVisible(find.text('回访'), 400);
    expect(find.textContaining(zone.formatDateTime(DateTime.utc(2026, 12, 11, 2))), findsOneWidget);
    await tester.scrollUntilVisible(find.text('日志一'), 400);
    expect(find.textContaining(zone.formatDateTime(DateTime.utc(2026, 12, 10, 1, 30))), findsOneWidget);
    expect(find.text('服务需求'), findsNothing);
  });

  testWidgets('mounted source page survives polling and drops a revoked source immediately', (tester) async {
    final backend = FakeBackend();
    var includeSource = true;
    var hold = false;
    final gate = Completer<FakeResponse>();
    Map<String, Object?> summary() => {
      'entryVisible': true, 'founder': false,
      'customerScope': {'all': false, 'customerIds': ['c1']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        if (includeSource)
          {'category': 'source', 'action': 'read', 'collection': true,
            'sourceKey': 'store', 'customerId': 'c1'},
      ],
    };
    backend.on('GET', '/crm/summary', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return FakeResponse(summary());
    });
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '客户甲',
      'sources': [{'sourceKey': 'store', 'name': '商城',
        'fieldLabels': {'goods_info': '商品信息'},
        'details': [{'id': 'd1', 'fields': {'goods_info': '画册'}}]}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmSourceListPage(customerId: 'c1', sourceKey: 'store')));
    await tester.pumpAndSettle();
    expect(find.text('记录 1'), findsOneWidget);
    hold = true;
    container.invalidate(crmSummaryProvider);
    await tester.pump();
    expect(find.byType(LoadingView), findsNothing);
    expect(find.text('记录 1'), findsOneWidget);
    gate.complete(FakeResponse(summary()));
    await tester.pumpAndSettle();
    expect(find.text('记录 1'), findsOneWidget);
    includeSource = false;
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    expect(find.text('记录 1'), findsNothing);
    expect(find.text('当前无可见来源记录'), findsOneWidget);
  });

  testWidgets('edit draft survives polling and is removed on account switch', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    var epoch = 1;
    var hold = false;
    final gate = Completer<FakeResponse>();
    Map<String, Object?> summary() => {'entryVisible': true, 'founder': true};
    backend.on('GET', '/crm/summary', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return FakeResponse(summary());
    });
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '青禾文创', 'kind': 'company', 'rowVersion': 1,
      'readableProfileFields': [
        'kind', 'name', 'phone', 'email', 'profileSource', 'remarks', 'createdAt',
      ],
      'phone': '021-55550001', 'email': '', 'profileSource': '', 'remarks': '',
      'contacts': [], 'sources': [],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'),
      accountEpoch: () => epoch);
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑客户资料'));
    await tester.pumpAndSettle();
    expect(find.text('编辑客户资料'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '青禾文创草稿');
    await tester.pump();
    expect(find.text('青禾文创草稿'), findsOneWidget);
    hold = true;
    container.invalidate(crmSummaryProvider);
    await tester.pump();
    expect(find.text('青禾文创草稿'), findsOneWidget);
    expect(find.text('正在检查客户权限'), findsNothing);
    gate.complete(FakeResponse(summary()));
    await tester.pumpAndSettle();
    expect(find.text('青禾文创草稿'), findsOneWidget);
    epoch = 2;
    container.invalidate(accountEpochProvider);
    await tester.pumpAndSettle();
    expect(find.text('账号已切换，请重新进入客户管理'), findsOneWidget);
    expect(find.text('青禾文创草稿'), findsNothing);
  });


  testWidgets('grant saves refuse a missing name dependency and include it when selected', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': [
      {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
    ]}));
    backend.on('GET', '/crm/grants', (_) => FakeResponse({
      'employees': [{'id': 'u1', 'displayName': '员工甲'}],
      'customers': [{'id': 'c1', 'name': '客户甲', 'kind': 'company'}],
      'sources': [], 'profileFields': [
        {'key': 'name', 'label': '客户名称'},
        {'key': 'kind', 'label': '客户类型'},
      ], 'contactFields': [], 'items': [],
    }));
    backend.on('PUT', '/crm/grants', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '员工');
    await tester.pumpAndSettle();
    await tester.tap(find.text('员工甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户甲').last);
    await tester.pumpAndSettle();
    final field = find.byType(DropdownButtonFormField<String>).at(1);
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户类型').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存授权'));
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    expect(backend.requestsFor('PUT', '/crm/grants'), isEmpty);
    expect(find.textContaining('请同时授予覆盖同一客户范围和期限的客户名称查看权'),
      findsOneWidget);
    await tester.ensureVisible(find.text('同时授予客户名称查看权'));
    await tester.tap(find.text('同时授予客户名称查看权'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存授权'));
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    final payload = backend.requestsFor('PUT', '/crm/grants').single.jsonBody;
    final grants = payload['grants']! as List;
    expect(grants.map((grant) => grant['fieldKey']), containsAll(['name', 'kind']));
    expect(grants.every((grant) => grant['category'] == 'profile'), isTrue);
  });

  testWidgets('failed grant save can be retried with the same operation key', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    var puts = 0;
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': [
      {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
    ]}));
    backend.on('GET', '/crm/grants', (_) => FakeResponse({
      'employees': [{'id': 'u1', 'displayName': '员工甲'}],
      'customers': [{'id': 'c1', 'name': '客户甲', 'kind': 'company'}],
      'sources': [], 'profileFields': [{'key': 'name', 'label': '客户名称'}],
      'contactFields': [], 'items': [],
    }));
    backend.on('PUT', '/crm/grants', (_) {
      puts++;
      return puts == 1
          ? FakeResponse({'code': 'SERVER_ERROR', 'message': '服务暂时不可用'}, status: 500)
          : FakeResponse({'items': []});
    });
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '员工');
    await tester.pumpAndSettle();
    await tester.tap(find.text('员工甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户甲').last);
    await tester.pumpAndSettle();
    final category = find.byType(DropdownButtonFormField<String>).first;
    await tester.ensureVisible(category);
    await tester.tap(category);
    await tester.pumpAndSettle();
    await tester.tap(find.text('跟进日志').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('同时授予客户名称查看权'));
    await tester.tap(find.text('同时授予客户名称查看权'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存授权'));
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    expect(find.text('无法保存'), findsOneWidget);
    expect(puts, 1);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(puts, 2);
    final writes = backend.requestsFor('PUT', '/crm/grants');
    expect(writes, hasLength(2));
    expect(writes.first.headers['Idempotency-Key'], isNotNull);
    expect(writes.last.headers['Idempotency-Key'], writes.first.headers['Idempotency-Key']);
  });

  testWidgets('grant options show a retry after a load failure', (tester) async {
    final backend = FakeBackend();
    var loads = 0;
    backend.on('GET', '/crm/grants', (_) {
      loads++;
      return loads == 1
          ? FakeResponse({'code': 'SERVER_ERROR', 'message': '服务暂时不可用'}, status: 500)
          : FakeResponse({
              'employees': [{'id': 'u1', 'displayName': '员工甲'}],
              'customers': [], 'sources': [], 'profileFields': [], 'contactFields': [], 'items': [],
            });
    });
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView()));
    await tester.pumpAndSettle();
    expect(find.text('加载失败'), findsOneWidget);
    expect(loads, 1);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('加载失败'), findsNothing);
  });

  testWidgets('repeated permission polls keep the customer list in place', (tester) async {
    final backend = FakeBackend();
    var summaryLoads = 0;
    backend.on('GET', '/crm/summary', (_) {
      summaryLoads++;
      return FakeResponse({
        'entryVisible': true, 'founder': false,
        'customerScope': {'all': true}, 'grants': [
          {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'allCustomers': true},
        ],
      });
    });
    backend.on('GET', '/crm/customers', (_) => FakeResponse({
      'items': [{'id': 'c1', 'name': '客户甲'}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户甲'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      final before = summaryLoads;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(summaryLoads, greaterThan(before));
      expect(find.byType(LoadingView), findsNothing);
      expect(find.text('客户甲'), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsOneWidget);
    }
  });


  testWidgets('failed permission recheck removes stale rows and offers retry', (tester) async {
    final backend = FakeBackend();
    var fail = false;
    backend.on('GET', '/crm/summary', (_) => fail
        ? FakeResponse({'code': 'SERVER_ERROR', 'message': '权限校验失败'}, status: 500)
        : FakeResponse({
            'entryVisible': true, 'founder': false,
            'customerScope': {'all': true}, 'grants': [
              {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'allCustomers': true},
            ],
          }));
    backend.on('GET', '/crm/customers', (_) => FakeResponse({
      'items': [{'id': 'c1', 'name': '客户甲'}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户甲'), findsOneWidget);
    fail = true;
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    expect(find.text('客户甲'), findsNothing);
    expect(find.text('重试'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('客户甲'), findsOneWidget);
  });
}
