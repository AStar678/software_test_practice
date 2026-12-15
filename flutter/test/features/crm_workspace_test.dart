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
    expect(router.configuration.findMatch(Uri.parse(AppRoutes.stats)).isError, isFalse);
  });

  testWidgets('source record renders readable labels and fields', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true,
      'customerScope': {'all': true},
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '客户甲',
      'sources': [{
        'sourceKey': 'store', 'name': '商城',
        'fieldLabels': {'goods_info': '商品信息', 'pay_status': '支付状态', 'address': '收货地址'},
        'details': [{
          'id': 'order1', 'fields': {'goods_info': '商品甲', 'pay_status': '已支付', 'address': '旧收货地址'},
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

  testWidgets('follow-up filter reaches later customer and task pages', (tester) async {
    final backend = FakeBackend();
    final user = employeeUser();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'customerScope': {'all': true},
    }));
    backend.on('GET', '/crm/customers', (request) => FakeResponse(
      request.query['offset'] == null
          ? {'items': [{'id': 'c1', 'name': '首批客户'}], 'nextOffset': 1}
          : {'items': [{'id': 'c2', 'name': '后续客户'}]},
    ));
    backend.on('GET', '/crm/customers/c1/tasks', (_) => FakeResponse({'items': []}));
    backend.on('GET', '/crm/customers/c2/tasks', (request) => FakeResponse(
      request.query['offset'] == null
          ? {'items': [{'assigneeIds': ['other']}], 'nextOffset': 1}
          : {'items': [{'assigneeIds': [user.id]}]},
    ));
    final container = buildTestContainer(backend: backend, user: user);
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的待跟进'));
    await tester.pumpAndSettle();
    expect(find.text('首批客户'), findsNothing);
    expect(find.text('后续客户'), findsOneWidget);
  });

  testWidgets('customer detail shows four sections and one task preview', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']}, 'grants': [],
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
      'grants': [],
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

  testWidgets('expanded contact survives a customer projection refresh', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']}, 'grants': [],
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
    await tester.tap(find.text('王老师'));
    await tester.pumpAndSettle();
    expect(find.text('采购'), findsOneWidget);
    // 手动刷新会重建列表；展开状态写在 PageStorage 里，不能把联系人瓦片的
    // 展开布尔值当成列表的滚动偏移量再转成 double?。
    hold = true;
    container.invalidate(crmCustomerProvider('c1'));
    await tester.pump();
    expect(find.text('采购'), findsNothing);
    gate.complete(detail());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('采购'), findsOneWidget);
    expect(find.text('王老师'), findsOneWidget);
  });

  testWidgets('background permission refresh keeps the customer detail on screen', (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse summary() => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']}, 'grants': [],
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
      'customerScope': {'all': true}, 'grants': [],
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
        'authorName': '亚里士多德', 'createdAt': '2026-12-11',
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
    expect(find.text('2026-12-11'), findsOneWidget);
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
    expect(find.text('苏景昕、亚里士多德'), findsOneWidget);
    expect(find.textContaining('internal-'), findsNothing);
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
}
