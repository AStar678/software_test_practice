import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/features/crm/crm_customer_page.dart';
import 'package:pandora_employee/features/crm/crm_providers.dart';
import 'package:pandora_employee/features/crm/crm_workspace_page.dart';

import '../support/test_harness.dart';

void main() {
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
    expect(find.text('企业年卡'), findsOneWidget);
    await tester.tap(find.text('企业年卡'));
    await tester.pumpAndSettle();
    expect(find.text('参访权益'), findsOneWidget);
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
}
