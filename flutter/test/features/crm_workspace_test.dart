import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/widgets/state_views.dart';
import 'package:pandora_employee/features/crm/crm_customer_page.dart';
import 'package:pandora_employee/features/crm/crm_import_page.dart';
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

  testWidgets('report shows later detail rows counted by the totals', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true, 'report': true}));
    backend.on('GET', '/crm/reports/assignees', (_) => FakeResponse({'items': []}));
    backend.on('GET', '/crm/reports/follow-ups', (request) {
      final first = request.query['offset'] == null;
      return FakeResponse({
        'totals': {'customers': 1, 'tasks': 2, 'overdueTasks': 2},
        'tasks': [{'taskId': first ? 't1' : 't2', 'title': first ? '首批任务' : '后续任务'}],
        if (first) 'nextOffset': 1,
      });
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('首批任务'), findsOneWidget);
    expect(find.text('后续任务'), findsOneWidget);
    expect(find.text('待跟进客户 1 · 任务 2'), findsOneWidget);
  });

  testWidgets('report reloads current rows and totals on foreground return', (tester) async {
    final backend = FakeBackend();
    final resumedReport = Completer<FakeResponse>();
    var resumed = false;
    backend.on('GET', '/crm/summary', (_) =>
        FakeResponse({'entryVisible': true, 'report': true}));
    backend.on('GET', '/crm/reports/assignees', (_) => FakeResponse({
      'items': [{'id': 'u2', 'name': '负责人甲'}],
    }));
    backend.on('GET', '/crm/reports/follow-ups', (_) => resumed
        ? resumedReport.future
        : FakeResponse({
            'totals': {'customers': 2, 'tasks': 2, 'overdueTasks': 2},
            'tasks': [
              {'taskId': 't1', 'title': '已失权任务'},
              {'taskId': 't2', 'title': '仍可见任务'},
            ],
          }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部负责人'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('负责人甲').last);
    await tester.pumpAndSettle();
    tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged!(true);
    await tester.pumpAndSettle();
    expect(find.text('已失权任务'), findsOneWidget);
    expect(find.text('待跟进客户 2 · 任务 2'), findsOneWidget);

    final requests = backend.requestsFor('GET', '/crm/reports/follow-ups').length;
    resumed = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final reads = backend.requestsFor('GET', '/crm/reports/follow-ups');
    expect(reads, hasLength(requests + 1));
    expect(reads.last.query, containsPair('overdue', true));
    expect(reads.last.query, containsPair('employeeId', 'u2'));
    expect(find.text('已失权任务'), findsNothing);

    resumedReport.complete(FakeResponse({
      'totals': {'customers': 1, 'tasks': 1, 'overdueTasks': 1},
      'tasks': [{'taskId': 't2', 'title': '仍可见任务'}],
    }));
    await tester.pumpAndSettle();
    expect(find.text('已失权任务'), findsNothing);
    expect(find.text('仍可见任务'), findsOneWidget);
    expect(find.text('待跟进客户 1 · 任务 1'), findsOneWidget);
    expect(find.text('负责人甲'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
  });

  testWidgets('report keeps filters and a pending page through an unchanged authority poll', (tester) async {
    final backend = FakeBackend();
    final refresh = Completer<FakeResponse>();
    final laterPage = Completer<FakeResponse>();
    var delaySummary = false;
    var scoped = true;
    final allowed = {
      'entryVisible': true, 'report': true,
      'grants': [{'id': 'link-read', 'action': 'read', 'category': 'task_link'}],
    };
    backend.on('GET', '/crm/summary', (_) => delaySummary ? refresh.future : FakeResponse(allowed));
    backend.on('GET', '/crm/reports/assignees', (_) => FakeResponse({
      'items': [{'id': 'u2', 'name': '负责人甲'}],
    }));
    backend.on('GET', '/crm/reports/follow-ups', (request) {
      if (!scoped) return FakeResponse({'tasks': [], 'totals': {'tasks': 0}});
      if (request.query['offset'] == 1) return laterPage.future;
      return FakeResponse({
        'totals': {'customers': 1, 'tasks': 2, 'overdueTasks': 2},
        'tasks': [{'taskId': 't1', 'title': '首批任务'}],
        if (request.query['overdue'] == true) 'nextOffset': 1,
      });
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部负责人'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('负责人甲').last);
    await tester.pumpAndSettle();
    tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged!(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    delaySummary = true;
    final calls = backend.requestsFor('GET', '/crm/reports/follow-ups');
    expect(calls.last.query, containsPair('offset', 1));
    final summaryRequests = backend.requestsFor('GET', '/crm/summary').length;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(backend.requestsFor('GET', '/crm/summary'), hasLength(summaryRequests + 1));
    refresh.complete(FakeResponse(allowed));
    await tester.pump();
    laterPage.complete(FakeResponse({'tasks': [{'taskId': 't2', 'title': '后续任务'}]}));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    expect(find.text('负责人甲'), findsOneWidget);
    expect(find.text('首批任务'), findsOneWidget);
    expect(find.text('后续任务'), findsOneWidget);
    expect(find.text('待跟进客户 1 · 任务 2'), findsOneWidget);
    expect(backend.requestsFor('GET', '/crm/reports/follow-ups'), hasLength(calls.length));
    expect(calls.last.query, containsPair('employeeId', 'u2'));

    delaySummary = false;
    scoped = false;
    allowed['grants'] = [];
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    expect(find.text('首批任务'), findsNothing);
    expect(find.text('后续任务'), findsNothing);
    expect(find.text('待跟进客户 0 · 任务 0'), findsOneWidget);
  });

  testWidgets('import keeps the preview during refresh and reads back confirmation', (tester) async {
    tester.view.physicalSize = const Size(500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    var previewCount = 0;
    var enterprise = false;
    var founder = true;
    Map<String, Object?> preview() => {
      'id': 'b1', 'status': 'preview', 'rowVersion': enterprise ? 2 : 1, 'confirmable': true,
      'rows': [{'rowNo': 3, 'customerName': '新客户'}],
      'preview': {'customers': [
        {'userName': '已有客户', 'action': 'updated', 'rows': [2], 'details': [
          {'detailKey': 'A1', 'rows': [2], 'action': 'updated',
            'changes': [{'label': '订单金额', 'before': '10.00', 'after': '12.00'}]},
        ]},
        {'userName': '新客户', 'action': 'new', 'newCustomer': true,
          'kind': enterprise ? 'company' : 'personal', 'rows': [3]},
      ]},
    };
    backend.on('GET', '/crm/summary', (_) => FakeResponse({'entryVisible': true, 'founder': founder}));
    backend.on('GET', '/crm/source-templates', (_) => FakeResponse({
      'items': [{'key': 'store', 'name': '商城', 'active': true}],
    }));
    backend.on('GET', '/crm/grants', (_) => FakeResponse({'customers': []}));
    backend.on('POST', '/crm/imports/workbook', (_) => FakeResponse({
      'sheets': [{'name': '订单'}],
    }));
    backend.on('POST', '/crm/imports', (_) => FakeResponse(++previewCount == 1
        ? {'status': 'failed', 'error': {'message': '表头错误', 'issues': [
            {'cell': 'B1', 'message': '第二列必须为用户名称'},
          ]}}
        : preview()));
    backend.on('PUT', '/crm/imports/b1/resolutions', (request) {
      final resolution = (request.jsonBody['resolutions'] as List).single as Map;
      enterprise = resolution['newCustomerKind'] == 'company';
      return FakeResponse(preview());
    });
    backend.on('POST', '/crm/imports/b1/confirm', (_) => FakeResponse({'status': 'confirmed'}));
    backend.on('GET', '/crm/imports/b1', (_) => FakeResponse({
      'status': 'confirmed', 'result': {'createdCustomers': 1},
    }));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, ProviderScope(
      overrides: [crmWorkbookPickerProvider.overrideWithValue(() async => (name: '示例.xlsx', bytes: [1]))],
      child: const CrmWorkspacePage(section: 'import'),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择 Excel 文件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览导入'));
    await tester.pumpAndSettle();
    expect(find.text('表头错误'), findsOneWidget);
    expect(find.textContaining('B1'), findsOneWidget);
    await tester.tap(find.text('预览导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已有客户 · updated'));
    await tester.pumpAndSettle();
    expect(find.textContaining('订单金额：10.00 → 12.00'), findsOneWidget);
    await tester.tap(find.text('已有客户 · updated'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.edit_outlined));
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保持来源默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('企业客户').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新客户 · new'));
    await tester.pumpAndSettle();
    expect(find.text('企业客户'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('示例.xlsx'), findsOneWidget);
    expect(find.text('企业客户'), findsOneWidget);
    await tester.ensureVisible(find.text('确认导入'));
    await tester.tap(find.text('确认导入'));
    await tester.pumpAndSettle();
    expect(backend.requestsFor('GET', '/crm/imports/b1'), hasLength(1));
    expect(find.textContaining('createdCustomers: 1'), findsOneWidget);
    founder = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('示例.xlsx'), findsNothing);
    expect(find.text('当前账号无权访问此页面'), findsOneWidget);
  });

  testWidgets('report-only employee enters report without customer list', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true, 'founder': false, 'report': true,
      'customerScope': {'all': false, 'customerIds': []},
    }));
    backend.on('GET', '/crm/reports/follow-ups', (_) => FakeResponse({
      'totals': {'customers': 0, 'tasks': 0, 'overdueTasks': 0}, 'tasks': [],
    }));
    backend.on('GET', '/crm/reports/assignees', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户报表'), findsOneWidget);
    expect(backend.requestsFor('GET', '/crm/customers'), isEmpty);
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
      'entryVisible': authorized, 'founder': false, 'report': true,
      'customerScope': {'all': false, 'customerIds': []},
      'serverNow': '2026-12-10T08:00:00Z',
      'nextGrantExpiry': authorized ? '2026-12-10T08:00:01Z' : null,
    }));
    backend.on('GET', '/crm/reports/follow-ups', (_) => FakeResponse({
      'totals': {'customers': 0, 'tasks': 0, 'overdueTasks': 0}, 'tasks': [],
    }));
    backend.on('GET', '/crm/reports/assignees', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户报表'), findsOneWidget);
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
