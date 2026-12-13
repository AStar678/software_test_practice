import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/widgets/state_views.dart';
import 'package:pandora_employee/features/crm/crm_customer_page.dart';
import 'package:pandora_employee/features/crm/crm_providers.dart';
import 'package:pandora_employee/features/crm/crm_workspace_page.dart';
import 'package:pandora_employee/features/tasks/presentation/task_detail_page.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets('partial expiry removes order fields from an open drill-down', (tester) async {
    final backend = FakeBackend();
    var expired = false;
    final stale = Completer<FakeResponse>();
    var holdNext = false;
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true,
      'customerScope': {'all': true},
      'serverNow': '2026-12-10T08:00:00Z',
      'nextGrantExpiry': expired ? null : '2026-12-10T08:00:02Z',
    }));
    FakeResponse detail(bool full) => FakeResponse({
      'id': 'c1', 'name': '客户甲',
      'sources': [{
        'sourceKey': 'store', 'name': '商城',
        if (full) 'latestOrderStatus': '待发货',
        'details': [{
          'id': 'order1', 'detailKey': 'ORD-1',
          'fields': {'goods_info': '商品甲', 'pay_status': '已支付',
            if (full) 'address': '旧收货地址'},
        }],
      }],
    });
    backend.on('GET', '/crm/customers/c1', (_) {
      if (holdNext) { holdNext = false; return stale.future; }
      return detail(!expired);
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('待发货'), findsOneWidget);
    await tester.tap(find.text('商城'));
    await tester.pumpAndSettle();
    expect(find.textContaining('商品信息：商品甲'), findsOneWidget);
    expect(find.textContaining('支付状态：已支付'), findsOneWidget);
    await tester.tap(find.text('ORD-1'));
    await tester.pumpAndSettle();
    expect(find.text('旧收货地址'), findsOneWidget);
    holdNext = true;
    container.invalidate(crmCustomerProvider('c1'));
    await tester.pump();
    expect(find.text('旧收货地址'), findsNothing);
    expired = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    stale.complete(detail(true));
    await tester.pumpAndSettle();
    expect(find.text('旧收货地址'), findsNothing);
    expect(find.text('商品甲'), findsOneWidget);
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

  testWidgets('customer detail shows projected fields and linked task only', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': false,
      'customerScope': {'all': false, 'customerIds': ['c1']}, 'grants': [],
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '青禾文创',
      'tasks': [{'taskId': 't1', 'title': '跟进订单', 'overdue': false}],
      'contacts': [{'id': 'co1', 'name': '王老师', 'phone': '13800000000'}],
      'sources': [{'sourceKey': 'store', 'name': '商城',
        'summary': {'member_expiry': '2027-01-01'},
        'details': [{'detailKey': 'O-1', 'fields': {'paid_amount': '128.00'}}],
        'memberships': []}, {'sourceKey': 'annual_pass', 'name': '年卡',
        'summary': {}, 'details': [], 'memberships': [{
          'id': 'm1', 'fields': {'membership_type': '企业年卡', 'end_date': '2027-01-01'},
          'benefits': [{'id': 'b1', 'fields': {'benefit_name': '参访权益', 'remaining': 2},
            'fulfillments': [{'id': 'f1', 'fields': {'fulfillment_amount': 1}}]}],
        }]}],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container,
        const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('跟进订单'), findsOneWidget);
    expect(find.text('商城'), findsOneWidget);
    expect(find.textContaining('member_expiry'), findsOneWidget);
    expect(find.text('王老师'), findsOneWidget);
    await tester.tap(find.text('年卡'));
    await tester.pumpAndSettle();
    final membership = find.byWidgetPredicate((widget) =>
        widget is ExpansionTile &&
        widget.title is Text &&
        (widget.title as Text).data == '企业年卡');
    expect(membership, findsOneWidget);
    await tester.ensureVisible(membership);
    await tester.tap(membership);
    await tester.pumpAndSettle();
    expect(find.text('参访权益'), findsWidgets);
    expect(find.text('收货地址'), findsNothing);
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
}
