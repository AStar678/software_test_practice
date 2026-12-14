import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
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
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true}));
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

  testWidgets('customer task page shows completed tasks under the dedicated route', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true}));
    backend.on('GET', '/crm/customers/c1/tasks', (_) => FakeResponse({
      'items': [
        {'taskId': 't1', 'title': '已完成任务', 'executionState': 'done', 'done': true},
        {'taskId': 't2', 'title': '进行中任务', 'executionState': 'doing'},
      ],
      'total': 2,
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerTasksPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('已完成任务'), findsOneWidget);
    expect(find.text('进行中任务'), findsOneWidget);
    expect(find.text('已完成'), findsWidgets);
  });

  testWidgets('grant home separates giving grants from current grants', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/grants', (_) => FakeResponse({
      'employees': [
        {'id': 'u1', 'displayName': '亚里士多德', 'departmentName': '制作部'},
      ],
      'customers': [{'id': 'c1', 'name': '青禾文创', 'kind': 'company'}],
      'sources': [], 'profileFields': [], 'contactFields': [], 'items': [],
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser(role: 'founder'));
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const Scaffold(body: CrmGrantsView())));
    await tester.pumpAndSettle();
    expect(find.text('给予授权'), findsOneWidget);
    expect(find.text('当前生效授权'), findsOneWidget);
  });

  testWidgets('grant flow keeps employee and customer choices across steps', (tester) async {
    final backend = FakeBackend();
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
    await tester.pumpWidget(wrapWithScope(container, const Scaffold(body: CrmGrantsView())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('给予授权'));
    await tester.pumpAndSettle();
    expect(find.text('搜索员工'), findsOneWidget);
    await tester.tap(find.text('亚里士多德'));
    await tester.pumpAndSettle();
    expect(find.text('搜索客户'), findsOneWidget);
    await tester.tap(find.text('青禾文创'));
    await tester.pumpAndSettle();
    expect(find.text('授权项'), findsOneWidget);
    expect(find.textContaining('亚里士多德'), findsWidgets);
    expect(find.textContaining('青禾文创'), findsWidgets);
  });
}
