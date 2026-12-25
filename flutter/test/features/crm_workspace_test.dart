import 'dart:async';
import 'package:pandora_employee/core/errors/app_error.dart';
import 'package:pandora_employee/features/crm/crm_contact_validation.dart';
import 'package:pandora_employee/features/crm/crm_profile_dialog.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/company/company_date.dart';
import 'package:pandora_employee/core/company/workspace_clock.dart';
import 'package:pandora_employee/core/providers.dart';
import 'package:pandora_employee/core/router/app_router.dart';
import 'package:pandora_employee/core/session/credential_store.dart';
import 'package:pandora_employee/core/session/session_manager.dart';
import 'package:pandora_employee/core/widgets/state_views.dart';
import 'package:pandora_employee/features/crm/crm_access_view.dart';
import 'package:pandora_employee/features/crm/crm_customer_page.dart';
import 'package:pandora_employee/features/crm/crm_follow_up_timeline.dart';
import 'package:pandora_employee/features/crm/crm_task_pages.dart';
import 'package:pandora_employee/features/crm/crm_grants_page.dart';
import 'package:pandora_employee/features/crm/crm_providers.dart';
import 'package:pandora_employee/features/crm/crm_workspace_page.dart';
import 'package:pandora_employee/features/tasks/presentation/task_detail_page.dart';

import '../support/test_harness.dart';

Map<String, Object?> secondaryAccess(
  List<String> categories, {
  String? expiry,
}) => {
  'entryVisible': true,
  'customerScope': {
    'all': false,
    'customerIds': ['c1'],
  },
  'grants': [
    {
      'category': 'profile',
      'action': 'read',
      'fieldKey': 'name',
      'customerId': 'c1',
    },
    for (final category in categories)
      {
        'category': category,
        'action': 'read',
        'collection': true,
        'customerId': 'c1',
      'expiresAt': expiry,
    },
  ],
  if (expiry != null) ...{
    'serverNow': '2026-12-10T08:00:00Z',
    'nextGrantExpiry': expiry,
  },
};

Map<String, Object?> storeAccess(List<String> fields) => {
  'entryVisible': true,
  'customerScope': {
    'all': false,
    'customerIds': ['c1'],
  },
  'grants': [
    {
      'category': 'profile',
      'action': 'read',
      'fieldKey': 'name',
      'customerId': 'c1',
    },
    for (final field in fields)
      {
        'category': 'source',
        'action': 'read',
        'fieldKey': field,
        'sourceKey': 'store',
        'customerId': 'c1',
      },
  ],
};

const crmStoreSampleFields = [
  'member_expiry',
  'member_note',
  'member_saved',
  'activity_count',
  'no_win_count',
  'order_no',
  'goods_info',
  'paid_amount',
  'order_status',
  'ordered_at',
  'pay_status',
];

Map<String, Object?> crmStoreSampleSummary() => {
  'memberExpiry': '2027-06-30',
  'membershipStatus': 'active',
  'memberNote': '重要会员',
  'memberSaved': '80.00',
  'activityCount': 3,
  'noWinCount': 0,
  'paidOrderCount': 2,
  'paidTotal': '300.00',
  'latestOrderAt': '2026-12-02T11:30:00',
  'latestOrder': {
    'goodsInfo': '联名礼盒',
    'paidAmount': '200.00',
    'orderStatus': '待发货',
  },
};

void main() {
  testWidgets('editing a company omits stored personal fields', (tester) async {
    Map<String, Object?>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: CrmProfileDialog(
          existing: const {
            'kind': 'company',
            'name': '原单位',
            'phone': 'legacy',
            'email': 'old',
          },
          fields: const {'name', 'kind', 'phone', 'email'},
          onSave: (values) async {
            saved = values;
          },
        ),
      ),
    );
    expect(find.byKey(const ValueKey('crm-profile-phone')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('crm-profile-name')),
      '新单位',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, {'name': '新单位'});
  });

  testWidgets('changing customers resets the store expansion', (tester) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({'entryVisible': true, 'founder': true}),
    );
    for (final id in ['c1', 'c2']) {
      backend.on(
        'GET',
        '/crm/customers/$id',
        (_) => FakeResponse({
          'id': id,
          'name': id,
          'contacts': [],
          'storeReadableFields': crmStoreSampleFields,
          'storeSummary': crmStoreSampleSummary(),
        }),
      );
      backend.on(
        'GET',
        '/crm/customers/$id/follow-ups',
        (_) => FakeResponse({'items': [], 'total': 0}),
      );
    }
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    Future<void> view(String id) async {
      await tester.pumpWidget(
        wrapWithScope(container, CrmCustomerPage(customerId: id)),
      );
      await tester.pumpAndSettle();
      expect(find.text('展开'), findsOneWidget);
    }

    await view('c1');
    await tester.tap(find.text('展开'));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    await view('c2');
    await view('c1');
  });

  test('contact validation accepts readable separators and unchanged legacy values', () {
    for (final value in [
      '13800138000',
      '010-12345678',
      '+44 20 7946 0958',
      '  ',
    ]) {
      expect(crmContactError('phone', value), isNull);
    }
    for (final value in [
      'abc',
      '123',
      '++86',
      '010--12345678',
      '1' * 40,
      '1' * 41,
    ]) {
      expect(crmContactError('phone', value), phoneError);
    }
    expect(crmContactError('phone', 'abc', previous: 'abc'), isNull);
    for (final value in [
      'a..b@example.com',
      'a@',
      'a@-b.com',
      'a@@b',
      '${'a' * 195}@b.com',
    ]) {
      expect(crmContactError('email', value), emailError);
    }
    expect(crmContactError('email', '${'a' * 194}@b.com'), isNull);
    expect(crmContactError('email', ' a+b@example.com '), isNull);
  });

  testWidgets(
    'profile preserves drafts through type switches and field failures',
    (tester) async {
      final saved = <Map<String, Object?>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => CrmProfileDialog(
                    fields: const {'kind', 'phone', 'email', 'name'},
                    onSave: (values) async {
                      saved.add(values);
                      if (saved.length == 1) {
                        throw ApiException(
                          kind: ApiErrorKind.validation,
                          message: emailError,
                          code: 'INVALID_EMAIL',
                        );
                      }
                    },
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      Finder field(String key) => find.byKey(ValueKey('crm-profile-$key'));
      await tap('打开');
      await tester.enterText(field('name'), '测试');
      await tester.enterText(field('phone'), 'abc');
      await tester.enterText(field('email'), 'a@@b');
      await tap('保存');
      expect(saved, isEmpty);
      expect(find.text(phoneError), findsOneWidget);
      expect(find.text(emailError), findsOneWidget);
      await tap('个人客户');
      await tap('企业客户');
      expect(field('phone'), findsNothing);
      await tap('企业客户');
      await tap('个人客户');
      expect(find.text('abc'), findsOneWidget);
      await tester.enterText(field('phone'), '010-12345678');
      await tester.enterText(field('email'), 'a+b@example.com');
      await tap('保存');
      expect(find.text(emailError), findsOneWidget);
      expect(find.text('010-12345678'), findsOneWidget);
      await tester.enterText(field('email'), 'fixed@example.com');
      await tap('保存');
      expect(saved.last['email'], 'fixed@example.com');
      await tap('打开');
      await tester.enterText(field('name'), '单位');
      await tester.enterText(field('phone'), 'abc');
      await tap('个人客户');
      await tap('企业客户');
      await tap('保存');
      expect(saved.last, {'kind': 'company', 'name': '单位'});
    },
  );

  testWidgets(
    'narrow large text store supports both collapse actions, refresh and revocation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final backend = FakeBackend();
      var fields = crmStoreSampleFields;
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(storeAccess(fields)),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '客户甲',
          'contacts': [],
          'storeReadableFields': crmStoreSampleFields,
          'storeSummary': {
            ...crmStoreSampleSummary(),
            'membershipStatus': 'expired',
            'memberSaved': '30.00',
            'memberNote': '长备注' * 50,
            'activityCount': 0,
            'paidTotal': '48.00',
            'latestOrder': {'goodsInfo': '商品明细' * 50, 'paidAmount': '48.00'},
          },
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('累计实付 48.00 元'), findsOneWidget);
      expect(find.text('已到期'), findsOneWidget);
      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tap('展开');
      expect(find.text('30.00 元'), findsOneWidget);
      expect(find.text('商品明细' * 50), findsOneWidget);
      await tap('收起额外信息');
      expect(find.text('额外信息').hitTestable(), findsOneWidget);
      await tap('展开');
      await tap('收起');
      fields = ['activity_count'];
      container.invalidate(crmSummaryProvider);
      await tester.pumpAndSettle();
      expect(find.text('累计实付 48.00 元'), findsNothing);
      await tap('展开');
      container.invalidate(crmCustomerProvider('c1'));
      await tester.pumpAndSettle();
      expect(find.text('0 次'), findsOneWidget);
      expect(find.text('会员情况'), findsNothing);
      fields = [];
      container.invalidate(crmSummaryProvider);
      await tester.pumpAndSettle();
      expect(find.text('额外信息'), findsNothing);
    },
  );

  test('retired CRM report path is absent and ordinary Statistics matches', () {
    final user = employeeUser();
    final session = SessionManager(
      api: FakeAuthGateway(user),
      store: MemoryCredentialStore(),
      clock: WorkspaceClock(),
    );
    addTearDown(session.dispose);
    final container = buildTestContainer(
      backend: FakeBackend(),
      user: user,
      accountEpoch: () => 1,
      sessionManager: session,
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    addTearDown(router.dispose);
    expect(
      router.configuration.findMatch(Uri.parse('/business/stats')).isError,
      isTrue,
    );
    expect(
      router.configuration
          .findMatch(Uri.parse(AppRoutes.businessRecords))
          .isError,
      isTrue,
    );
    expect(
      router.configuration.findMatch(Uri.parse(AppRoutes.stats)).isError,
      isFalse,
    );
    expect(
      router.configuration
          .findMatch(Uri.parse('/business/customers/c1/sources/store'))
          .isError,
      isTrue,
    );
    expect(
      router.configuration
          .findMatch(
            Uri.parse('/business/customers/c1/sources/store/records/order1'),
          )
          .isError,
      isTrue,
    );
    expect(
      router.configuration
          .findMatch(Uri.parse('/business/customers/c1/follow-ups'))
          .isError,
      isTrue,
    );
    expect(
      router.configuration
          .findMatch(Uri.parse('/business/customers/c1/tasks'))
          .isError,
      isFalse,
    );
  });

  testWidgets(
    'customer detail expands the fixed store summary without source navigation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(storeAccess(crmStoreSampleFields)),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '青禾文创',
          'kind': 'company',
          'contacts': [],
          'storeSummary': crmStoreSampleSummary(),
          'storeReadableFields': crmStoreSampleFields,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('会员情况'),findsNothing);
      await tester.tap(find.text('额外信息'));
      await tester.pumpAndSettle();
      for (final text in [
        '会员情况',
        '会员到期日',
        '2027-06-30',
        '有效',
        '会员备注',
        '重要会员',
        '已享权益及活动',
        '累计已省',
        '80.00 元',
        '参与活动',
        '3 次',
        '未中奖',
        '0 次',
        '消费情况',
        '已支付',
        '2 笔',
        '累计实付',
        '300.00 元',
        '最近下单时间',
        '2026-12-02 11:30',
        '最近订单商品',
        '联名礼盒',
        '最近订单实付金额',
        '200.00 元',
        '最近订单状态',
        '待发货',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('信息来源'), findsNothing);
      expect(find.text('查看'), findsNothing);
      expect(find.text('商城'), findsNothing);
    },
  );

  testWidgets(
    'store summary hides missing field dependencies and drops revoked fields',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      var fields = ['member_expiry', 'order_no', 'ordered_at', 'goods_info'];
      var hold = false;
      final gate = Completer<FakeResponse>();
      FakeResponse detail() => FakeResponse({
        'id': 'c1',
        'name': '青禾文创',
        'kind': 'company',
        'contacts': [],
        'storeSummary': crmStoreSampleSummary(),
        'storeReadableFields': fields,
      });
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(storeAccess(fields)),
      );
      backend.on('GET', '/crm/customers/c1', (_) {
        if (hold) {
          hold = false;
          return gate.future;
        }
        return detail();
  });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('会员情况'),findsNothing);
      await tester.tap(find.text('额外信息'));
      await tester.pumpAndSettle();
      expect(find.text('会员到期日'), findsOneWidget);
      expect(find.text('最近下单时间'), findsOneWidget);
      expect(find.text('最近订单商品'), findsOneWidget);
      expect(find.text('累计已省'), findsNothing);
      expect(find.text('已支付'), findsNothing);
      expect(find.text('累计实付'), findsNothing);
      expect(find.text('最近订单实付金额'), findsNothing);
      expect(find.text('最近订单状态'), findsNothing);

      // Revoke the remaining order and benefit authorities; the old detail response is still held.
      fields = ['member_expiry'];
      hold = true;
      container.invalidate(crmSummaryProvider);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('会员到期日'), findsOneWidget);
      expect(find.text('最近下单时间'), findsNothing);
      expect(find.text('最近订单商品'), findsNothing);
      expect(find.text('会员备注'), findsNothing);
      gate.complete(detail());
      await tester.pumpAndSettle();
      expect(find.text('会员到期日'), findsOneWidget);
      expect(find.text('消费情况'), findsNothing);
      expect(find.text('最近下单时间'), findsNothing);
    },
  );

  testWidgets(
    'authorized zero values render as zero while missing values show unset',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(storeAccess(crmStoreSampleFields)),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '青禾文创',
          'kind': 'company',
          'contacts': [],
          'storeSummary': {
            'memberExpiry': null,
            'memberNote': null,
            'memberSaved': '0.00',
            'activityCount': 0,
            'noWinCount': 0,
            'paidOrderCount': 0,
            'paidTotal': '0.00',
            'latestOrderAt': null,
        },
          'storeReadableFields': crmStoreSampleFields,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('会员情况'),findsNothing);
      await tester.tap(find.text('额外信息'));
      await tester.pumpAndSettle();
      expect(find.text('会员到期日'), findsOneWidget);
      expect(find.text('未设置'), findsWidgets);
      expect(find.text('累计已省'), findsOneWidget);
      expect(find.text('0.00 元'), findsWidgets);
      expect(find.text('0 次'), findsWidgets);
      expect(find.text('0 笔'), findsOneWidget);
      expect(find.text('最近下单时间'), findsOneWidget);
      expect(find.text('到期状态'), findsNothing);
      expect(find.text('最近订单商品'), findsNothing);
    },
  );

  testWidgets(
    'a mounted task drops its customer projection and retains task controls',
    (tester) async {
    final backend = FakeBackend();
    var linked = true;
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({'entryVisible': true}),
      );
      backend.on(
        'GET',
        '/tasks/t1',
        (_) => FakeResponse({
          'id': 't1',
          'title': '普通任务',
          'published': true,
          'executionState': 'doing',
          'editableFields': ['title'],
          'assigneeIds': ['u1'],
      if (linked) 'customer': {'id': 'c1', 'name': '关联客户甲'},
        }),
      );
      backend.on(
        'GET',
        '/tasks/t1/comments',
        (_) => FakeResponse({'items': []}),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const TaskDetailPage(taskId: 't1')),
      );
    await tester.pumpAndSettle();
    expect(find.text('关联客户甲'), findsOneWidget);
    linked = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('关联客户甲'), findsNothing);
    expect(find.text('普通任务'), findsOneWidget);
    expect(find.text('编辑任务'), findsOneWidget);
    },
  );

  testWidgets(
    'background permission refresh keeps the linked customer on the task detail',
    (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse task() => FakeResponse({
        'id': 't1',
        'title': '普通任务',
        'published': true,
        'executionState': 'doing',
        'editableFields': ['title'],
        'assigneeIds': ['u1'],
      'customer': {'id': 'c1', 'name': '关联客户甲'},
    });
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({'entryVisible': true}),
      );
    backend.on('GET', '/tasks/t1', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return task();
    });
      backend.on(
        'GET',
        '/tasks/t1/comments',
        (_) => FakeResponse({'items': []}),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const TaskDetailPage(taskId: 't1')),
      );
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
    },
  );

  testWidgets(
    'active filter is sent to the server without per-customer task requests',
    (tester) async {
    final backend = FakeBackend();
    final user = employeeUser();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({
          'entryVisible': true,
          'customerScope': {'all': true},
          'grants': [
            {
              'category': 'profile',
              'action': 'read',
              'fieldKey': 'name',
              'allCustomers': true,
            },
      ],
        }),
      );
      backend.on(
        'GET',
        '/crm/customers',
        (request) => FakeResponse({
      'items': request.query['active'] == 'true'
              ? [
                  {'id': 'c2', 'name': '活跃客户'},
                ]
              : [
                  {'id': 'c1', 'name': '普通客户'},
                  {'id': 'c2', 'name': '活跃客户'},
                ],
        }),
      );
    final container = buildTestContainer(backend: backend, user: user);
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmWorkspacePage()),
      );
    await tester.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('活跃中'), findsOneWidget);
    expect(find.text('我的待跟进'), findsNothing);
    await tester.tap(find.text('活跃中'));
    await tester.pumpAndSettle();
    expect(find.text('普通客户'), findsNothing);
    expect(find.text('活跃客户'), findsOneWidget);
      expect(
        backend.requestsFor('GET', '/crm/customers').last.query['active'],
        'true',
      );
      expect(
        backend.requests
            .where((request) => request.path.contains('/tasks'))
            .isEmpty,
        isTrue,
      );
    },
  );

  testWidgets(
    'customer list sorts by pinyin and navigates A-Z and # through the index',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var revoked = false;
      final backend = FakeBackend();
      Map<String, Object?> summary() => revoked
          ? {
              'entryVisible': true,
              'customerScope': {
                'all': false,
                'customerIds': ['q1'],
              },
              'grants': [
                {
                  'category': 'profile',
                  'action': 'read',
                  'fieldKey': 'name',
                  'customerId': 'q1',
                },
              ],
            }
          : {
              'entryVisible': true,
              'customerScope': {'all': true},
              'grants': [
                {
                  'category': 'profile',
                  'action': 'read',
                  'fieldKey': 'name',
                  'allCustomers': true,
                },
              ],
            };
      backend.on('GET', '/crm/summary', (_) => FakeResponse(summary()));
      final rows = <Map<String, Object?>>[
        {'id': 'a1', 'name': '阿基米德'},
        for (var i = 0; i < 30; i++) {'id': 'a-extra-$i', 'name': '阿长名 $i'},
        {'id': 'c1', 'name': '长沙'},
        {'id': 'c2', 'name': '重庆'},
        {'id': 'q1', 'name': '青禾文创'},
        {'id': 'z1', 'name': 'Zed'},
        {'id': 'h1', 'name': '123客户'},
      ];
      backend.on('GET', '/crm/customers', (request) {
        final query = request.query['q']?.toString() ?? '';
        return FakeResponse({
          'items': query.isEmpty
              ? rows
              : rows
                    .where((row) => (row['name']! as String).contains(query))
                    .toList(),
  });
      });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmWorkspacePage()),
      );
      await tester.pumpAndSettle();

      double groupY(String letter) =>
          tester.getTopLeft(find.byKey(ValueKey('crm-group-label-$letter'))).dy;
      expect(groupY('A'), lessThan(groupY('C')));
      expect(groupY('C'), lessThan(groupY('Q')));
      expect(groupY('Q'), lessThan(groupY('Z')));
      expect(groupY('Z'), lessThan(groupY('#')));
      expect(find.byKey(const ValueKey('crm-group-label-B')), findsNothing);

      double scrollOffset() {
        final scrollable = find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        );
        return tester.state<ScrollableState>(scrollable).position.pixels;
      }

      String feedback() => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('crm-initial-feedback')),
              matching: find.byType(Text),
            ),
          )
          .data!;

      await tester.tap(find.byKey(const ValueKey('crm-index-Z')));
      await tester.pumpAndSettle();
      expect(scrollOffset(), greaterThan(0));
      expect(feedback(), 'Z');
      expect(groupY('Z'), lessThan(600));

      final index = tester.getRect(
        find.byKey(const ValueKey('crm-initial-index')),
      );
      await tester.dragFrom(
        Offset(index.center.dx, index.top + 4),
        Offset(0, index.height - 8),
      );
      await tester.pumpAndSettle();
      expect(feedback(), '#');

      await tester.tap(find.byKey(const ValueKey('crm-index-B')));
      await tester.pumpAndSettle();
      expect(feedback(), 'B 暂无客户');
      expect(scrollOffset(), greaterThan(0));

      await tester.enterText(find.byType(TextField), '青禾');
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crm-group-label-A')), findsNothing);
      expect(find.byKey(const ValueKey('crm-group-label-Q')), findsOneWidget);
      final filteredOffset = scrollOffset();
      await tester.tap(find.byKey(const ValueKey('crm-index-Z')));
      await tester.pumpAndSettle();
      expect(feedback(), 'Z 暂无客户');
      expect(scrollOffset(), filteredOffset);
      await tester.tap(find.byTooltip('清除'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crm-group-label-A')), findsOneWidget);
      expect(find.byKey(const ValueKey('crm-group-label-Z')), findsOneWidget);
      expect(find.byKey(const ValueKey('crm-initial-feedback')), findsNothing);

      unawaited(
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh(),
      );
      await tester.pumpAndSettle();
      expect(groupY('A'), lessThan(groupY('C')));
      expect(find.byKey(const ValueKey('crm-initial-feedback')), findsNothing);

      revoked = true;
      container.invalidate(crmSummaryProvider);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crm-group-label-Q')), findsOneWidget);
      expect(find.byKey(const ValueKey('crm-group-label-A')), findsNothing);
      final revokedOffset = scrollOffset();
      await tester.tap(find.byKey(const ValueKey('crm-index-Z')));
      await tester.pumpAndSettle();
      expect(feedback(), 'Z 暂无客户');
      expect(scrollOffset(), revokedOffset);
    },
  );

  testWidgets('customer detail shows four sections and one task preview', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({
        'entryVisible': true,
        'founder': false,
        'report': false,
        'customerScope': {
          'all': false,
          'customerIds': ['c1'],
        },
      'grants': [
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'customerId': 'c1',
          },
          {
            'category': 'contact',
            'action': 'read',
            'collection': true,
            'customerId': 'c1',
          },
          {
            'category': 'source',
            'action': 'read',
            'collection': true,
            'sourceKey': 'store',
            'customerId': 'c1',
          },
          {
            'category': 'customer_task',
            'action': 'read',
            'collection': true,
            'customerId': 'c1',
          },
          {
            'category': 'follow_up',
            'action': 'read',
            'collection': true,
            'customerId': 'c1',
          },
        ],
      }),
    );
    backend.on(
      'GET',
      '/crm/customers/c1',
      (_) => FakeResponse({
        'id': 'c1',
        'name': '青禾文创',
        'kind': 'company',
        'contacts': [
          {'id': 'co1', 'name': '王老师', 'phone': '13800000000'},
        ],
        'storeSummary': {
          'memberExpiry': '2027-01-01',
          'membershipStatus': 'active',
        },
        'storeReadableFields': crmStoreSampleFields,
      'taskReadable': true,
        'tasks': [
          {'taskId': 't1', 'title': '跟进订单', 'executionState': 'doing'},
        ],
      'followUpReadable': true,
      }),
    );
    backend.on(
      'GET',
      '/crm/customers/c1/follow-ups',
      (_) => FakeResponse({
        'items': [
          {
            'id': 'f1',
            'body': '首次跟进',
            'authorName': '亚里士多德',
            'createdAt': '2026-12-10T00:00:00Z',
          },
        ],
        'total': 1,
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('基础信息'), findsOneWidget);
    expect(find.text('王老师'), findsOneWidget);
    expect(find.text('额外信息'), findsOneWidget);
    await tester.ensureVisible(find.text('额外信息'));
    await tester.tap(find.text('额外信息'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('会员到期日'), 100);
    expect(find.text('会员到期日'), findsOneWidget);
    expect(find.text('任务'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('跟进订单'), 400);
    expect(find.text('跟进订单'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('跟进日志'), 400);
    expect(find.text('跟进日志'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('首次跟进'), 400);
    expect(find.text('首次跟进'), findsOneWidget);
    expect(find.text('商城'), findsNothing);
    expect(find.text('查看'), findsNothing);
  });

  testWidgets('revoked authority hides a late customer response', (
    tester,
  ) async {
    final backend = FakeBackend();
    final lateCustomer = Completer<FakeResponse>();
    var authorized = true;
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({
        'entryVisible': authorized,
        'founder': false,
        'report': false,
        'customerScope': {
          'all': false,
          'customerIds': authorized ? ['c1'] : [],
        },
      'grants': authorized
            ? [
                {
                  'category': 'profile',
                  'action': 'read',
                  'fieldKey': 'name',
                  'customerId': 'c1',
                },
              ]
          : [],
      }),
    );
    backend.on('GET', '/crm/customers/c1', (_) => lateCustomer.future);
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
    );
    await tester.pump();
    authorized = false;
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    lateCustomer.complete(FakeResponse({'id': 'c1', 'name': '已撤权客户'}));
    await tester.pumpAndSettle();
    expect(find.text('已撤权客户'), findsNothing);
    expect(find.text('当前账号无权访问客户管理'), findsOneWidget);
  });

  testWidgets('known grant expiry clears the module at its deadline', (
    tester,
  ) async {
    final backend = FakeBackend();
    var authorized = true;
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({
        'entryVisible': authorized,
        'founder': false,
        'customerScope': {
          'all': false,
          'customerIds': authorized ? ['c1'] : [],
        },
      'serverNow': '2026-12-10T08:00:00Z',
      'nextGrantExpiry': authorized ? '2026-12-10T08:00:01Z' : null,
      }),
    );
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    expect(find.text('客户管理'), findsOneWidget);
    authorized = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('当前账号无权访问此页面'), findsOneWidget);
  });

  testWidgets('customer list drops only expired names during summary refresh', (
    tester,
  ) async {
    final backend = FakeBackend();
    final refreshed = Completer<FakeResponse>();
    final reloaded = Completer<FakeResponse>();
    var refreshing = false;
    final initial = {
      'entryVisible': true,
      'customerScope': {
        'all': false,
        'customerIds': ['c1', 'c2'],
      },
      'serverNow': '2026-12-10T08:00:00Z',
      'nextGrantExpiry': '2026-12-10T08:00:01Z',
      'grants': [
        for (final (id, expiry) in [('c1', '01'), ('c2', '30')])
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'customerId': id,
            'expiresAt': '2026-12-10T08:00:${expiry}Z',
          },
      ],
    };
    backend.on(
      'GET',
      '/crm/summary',
      (_) => refreshing ? refreshed.future : FakeResponse(initial),
    );
    final oldPage = {
      'items': [
        {'id': 'c1', 'name': '限时客户'},
        {'id': 'c2', 'name': '仍可见客户'},
      ],
    };
    backend.on(
      'GET',
      '/crm/customers',
      (_) => refreshing ? reloaded.future : FakeResponse(oldPage),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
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
    refreshed.complete(
      FakeResponse({
      ...initial,
      'serverNow': '2026-12-10T08:00:01Z',
      'nextGrantExpiry': null,
        'customerScope': {
          'all': false,
          'customerIds': ['c2'],
        },
      'grants': [
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'customerId': 'c2',
          },
      ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('限时客户'), findsNothing);
    expect(find.text('仍可见客户'), findsOneWidget);
  });

  testWidgets('contact search drops stale matches when phone read is revoked', (
    tester,
  ) async {
    final backend = FakeBackend();
    final staleSearch = Completer<FakeResponse>();
    final recheckedSearch = Completer<FakeResponse>();
    const phone = '13800009901';
    var phoneReadable = true;
    var phoneSearches = 0;
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({
      ...secondaryAccess([]),
      'grants': [
        for (final field in ['name', if (phoneReadable) 'phone'])
            {
              'category': 'profile',
              'action': 'read',
              'fieldKey': field,
              'customerId': 'c1',
            },
      ],
      }),
    );
    FakeResponse linzhou() => FakeResponse({
      'items': [
        {'id': 'c1', 'name': '林舟'},
      ],
    });
    backend.on('GET', '/crm/customers', (request) {
      if (request.query['q'] != phone) return linzhou();
      phoneSearches++;
      if (!phoneReadable) return recheckedSearch.future;
      return phoneSearches == 1 ? linzhou() : staleSearch.future;
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), phone);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('林舟'), findsOneWidget);

    unawaited(
      tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh(),
    );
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

  testWidgets(
    'contact choice and readable fields survive a projection refresh',
    (tester) async {
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({
          'entryVisible': true,
          'founder': false,
          'report': false,
          'customerScope': {
            'all': false,
            'customerIds': ['c1'],
          },
      'grants': [
            {
              'category': 'profile',
              'action': 'read',
              'fieldKey': 'name',
              'customerId': 'c1',
            },
            {
              'category': 'contact',
              'action': 'read',
              'collection': true,
              'customerId': 'c1',
            },
      ],
        }),
      );
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse detail() => FakeResponse({
        'id': 'c1',
        'name': '青禾文创',
        'kind': 'company',
        'rowVersion': 1,
        'contacts': [
          {'id': 'co1', 'name': '王老师', 'title': '采购', 'phone': '13800000000'},
        ],
      'sources': [],
    });
    backend.on('GET', '/crm/customers/c1', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return detail();
    });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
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
    },
  );

  testWidgets(
    'background permission refresh keeps the customer detail on screen',
    (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse summary() => FakeResponse({
        'entryVisible': true,
        'founder': false,
        'report': false,
        'customerScope': {
          'all': false,
          'customerIds': ['c1'],
        },
      'grants': [
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'customerId': 'c1',
          },
          {
            'category': 'contact',
            'action': 'read',
            'fieldKey': 'name',
            'customerId': 'c1',
          },
      ],
    });
    backend.on('GET', '/crm/summary', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return summary();
    });
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '青禾文创',
          'rowVersion': 1,
          'contacts': [
            {'id': 'co1', 'name': '王老师', 'phone': '13800000000'},
          ],
      'sources': [],
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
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
    },
  );

  testWidgets(
    'background permission refresh keeps the customer list on screen',
    (tester) async {
    final backend = FakeBackend();
    var hold = false;
    final gate = Completer<FakeResponse>();
    FakeResponse summary() => FakeResponse({
        'entryVisible': true,
        'founder': false,
        'report': false,
        'customerScope': {'all': true},
        'grants': [
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'allCustomers': true,
          },
      ],
    });
    backend.on('GET', '/crm/summary', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return summary();
    });
      backend.on(
        'GET',
        '/crm/customers',
        (_) => FakeResponse({
          'items': [
            {'id': 'c1', 'name': '客户甲'},
          ],
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmWorkspacePage()),
      );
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
    },
  );

  testWidgets(
    'customer detail embeds the follow-up timeline with author and body',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(secondaryAccess(['follow_up'])),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '客户甲', 'contacts': []}),
      );
      backend.on(
        'GET',
        '/crm/customers/c1/follow-ups',
        (request) => FakeResponse({
      'items': [
            {
              'id': 'f2',
              'body': '第二次跟进',
              'authorName': '亚里士多德',
              'createdAt': '2026-12-11',
            },
            {
              'id': 'f1',
              'body': '首次跟进',
              'authorName': '苏景昕',
              'createdAt': '2026-12-10',
            },
      ],
      'total': 2,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
    await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('第二次跟进'), 400);
    expect(find.text('第二次跟进'), findsOneWidget);
    expect(find.text('首次跟进'), findsOneWidget);
    expect(find.text('亚里士多德'), findsOneWidget);
      final request = backend
          .requestsFor('GET', '/crm/customers/c1/follow-ups')
          .single;
      expect(request.query['limit'].toString(), '5');
      expect(request.query['offset'].toString(), '0');
      expect(find.text('更多'), findsNothing);
    },
  );

  testWidgets(
    'timeline append refreshes the newest entry and reports success',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    final access = secondaryAccess(['follow_up']);
    (access['grants'] as List).add({
        'category': 'follow_up',
        'action': 'create',
        'collection': true,
        'customerId': 'c1',
    });
    final rows = [
      for (var i = 6; i > 0; i--)
          {
            'id': 'f$i',
            'body': '既有跟进 $i',
            'authorName': '员工甲',
            'createdAt': '2026-12-10T00:00:00Z',
          },
    ];
    backend.on('GET', '/crm/summary', (_) => FakeResponse(access));
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '客户甲', 'contacts': []}),
      );
      backend.on('GET', '/crm/customers/c1/follow-ups', (request) {
        final limit = int.parse(request.query['limit'].toString());
        final offset = int.parse(request.query['offset'].toString());
        return FakeResponse({
          'items': rows.skip(offset).take(limit).toList(),
          'total': rows.length,
        });
      });
    backend.on('POST', '/crm/customers/c1/follow-ups', (request) {
      rows.insert(0, {
          'id': 'f-new',
        'body': request.jsonBody['body']! as String,
          'authorName': '亚里士多德',
          'createdAt': '2026-12-11T00:00:00Z',
      });
      return FakeResponse({'created': true});
    });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
    await tester.pumpAndSettle();
      await tester.tap(find.text('新增跟进'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新增的跟进记录');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('跟进日志已保存'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('新增的跟进记录'), 400);
    expect(find.text('亚里士多德'), findsOneWidget);
    expect(find.text('2026-12-11 08:00'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('既有跟进 6'), 200);
      expect(
        tester.getTopLeft(find.text('新增的跟进记录')).dy,
        lessThan(tester.getTopLeft(find.text('既有跟进 6')).dy),
      );
    },
  );

  testWidgets(
    'known expiry clears the inline timeline while the summary refresh is in flight',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    final refreshed = Completer<FakeResponse>();
    var refreshing = false;
      backend.on(
        'GET',
        '/crm/summary',
        (_) => refreshing
      ? refreshed.future
            : FakeResponse(
                secondaryAccess(['follow_up'], expiry: '2026-12-10T08:00:01Z'),
              ),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '客户甲', 'contacts': []}),
      );
      backend.on(
        'GET',
        '/crm/customers/c1/follow-ups',
        (_) => FakeResponse({
          'items': [
            {
              'id': 'f1',
              'body': '限时可见的日志',
              'authorName': '员工甲',
              'createdAt': '2026-12-10T00:00:00Z',
            },
          ],
          'total': 1,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
    await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('限时可见的日志'), 400);
    expect(find.text('限时可见的日志'), findsOneWidget);
    refreshing = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('限时可见的日志'), findsNothing);
      expect(find.text('跟进日志'), findsNothing);
    refreshed.complete(FakeResponse(secondaryAccess([])));
    await tester.pumpAndSettle();
      expect(find.text('限时可见的日志'), findsNothing);
      expect(find.text('跟进日志'), findsNothing);
      expect(find.text('客户甲'), findsWidgets);
    },
  );

  testWidgets(
    'customer task page shows completed tasks under the dedicated route',
    (tester) async {
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(secondaryAccess(['customer_task'])),
      );
      backend.on(
        'GET',
        '/crm/customers/c1/tasks',
        (request) => FakeResponse(
          request.query['offset'].toString() == '50'
              ? {
                  'items': [
                    {
                      'taskId': 't3',
                      'title': '下一页任务',
                      'executionState': 'done',
                    },
                  ],
                }
      : {
      'items': [
                    {
                      'taskId': 't1',
                      'title': '已完成任务',
                      'executionState': 'done',
                      'done': true,
                    },
                    {
                      'taskId': 't2',
                      'title': '进行中任务',
                      'executionState': 'doing',
                    },
      ],
      'total': 2,
      'nextOffset': 50,
                },
        ),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerTasksPage(customerId: 'c1')),
      );
    await tester.pumpAndSettle();
    expect(find.text('已完成任务'), findsOneWidget);
    expect(find.text('进行中任务'), findsOneWidget);
    expect(find.text('已完成'), findsWidgets);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('下一页任务'), findsOneWidget);
    },
  );

  testWidgets('completed tasks remain reachable beyond 200 results', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse(secondaryAccess(['customer_task'])),
    );
    backend.on('GET', '/crm/customers/c1/tasks', (request) {
      if (request.query['status'] != 'done') return FakeResponse({'items': []});
      final offset = int.parse(request.query['offset'].toString());
      final end = (offset + 50).clamp(0, 201);
      return FakeResponse({
        'items': [
          for (var i = offset; i < end; i++)
            {
              'taskId': 't$i',
              'title': '客户任务编号 ${i + 1}',
              'executionState': 'done',
            },
        ],
        'nextOffset': end < 201 ? end : null,
      });
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const CrmCustomerTasksPage(customerId: 'c1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '已完成'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.scrollUntilVisible(
        find.text('加载更多'),
        400,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(
      find.text('客户任务编号 201'),
      400,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('客户任务编号 201'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('a late task response stays hidden after partial revocation', (
    tester,
  ) async {
    final backend = FakeBackend();
    var categories = ['customer_task', 'follow_up'];
    final task = Completer<FakeResponse>();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse(secondaryAccess(categories)),
    );
    backend.on('GET', '/crm/customers/c1/tasks/t1', (_) => task.future);
    backend.on(
      'GET',
      '/crm/customers/c1/follow-ups',
      (_) => FakeResponse({
        'items': [
          {
            'id': 'f1',
            'body': '仍可查看的日志',
            'authorName': '员工甲',
            'createdAt': '2026-12-10T00:00:00Z',
          },
        ],
        'total': 1,
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const Material(
          child: Column(
            children: [
              Expanded(
                child: CrmCustomerTaskDetailPage(customerId: 'c1', taskId: 't1'),
              ),
              Expanded(
                child: CrmAccessView(
                  access: (
                    customerId: 'c1',
                    category: 'follow_up',
                    action: 'read',
                  ),
                  title: '跟进日志',
                  child: SingleChildScrollView(
                    child: CrmFollowUpTimeline(customerId: 'c1'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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

  testWidgets('task detail displays published body and assignee names', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse(secondaryAccess(['customer_task'])),
    );
    backend.on(
      'GET',
      '/crm/customers/c1/tasks/t1',
      (_) => FakeResponse({
        'title': '交付画册',
        'description': '检查印刷样张',
        'executionState': 'done',
        'priority': 'high',
        'allDay': false,
        'startAt': '2026-12-11T00:00:00Z',
        'dueAt': '2026-12-11T02:00:00Z',
        'assigneeNames': ['苏景昕', '亚里士多德'],
        'assigneeIds': ['internal-1', 'internal-2'],
      }),
    );
    var epoch = 1;
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => epoch,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        container,
        const CrmCustomerTaskDetailPage(customerId: 'c1', taskId: 't1'),
      ),
    );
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

  testWidgets('grant home separates giving grants from current grants', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({'entryVisible': true, 'founder': true}),
    );
    backend.on('GET', '/crm/customers', (_) => FakeResponse({'items': []}));
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(role: 'founder'),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('给予授权'), findsOneWidget);
    expect(find.text('当前生效授权'), findsOneWidget);
  });

  for (final width in [320.0,390.0]) {
    testWidgets('双人授权名单和范围在大字体下可滚动保存 $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      backend.on('GET','/crm/customers', (_) => FakeResponse({'items': [
        {'id':'c1','name':'青禾文创','kind':'company'}
      ]}));
      backend.on('GET','/crm/grants', (_) => FakeResponse({
        'employees': [
          for(final name in ['员工甲','员工乙'])
            {'id':name,'displayName':name,'departmentName':'动画制作与合成事业部','teamName':'特效与长镜头制作组'},
        ],
        'profileFields':[{'key':'name','label':'客户名称'}],
        'items':[],
      }));
      backend.on('PUT','/crm/grants', (_) => FakeResponse({}));
      final container=buildTestContainer(backend:backend,user:employeeUser(role:'founder'));
      addTearDown(container.dispose);
      await tester.pumpWidget(wrapWithScope(container, Builder(builder:(context) => MediaQuery(
        data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(1.4)),
        child:const CrmGrantsView(),
      ))));
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final target=find.text(text).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField),'员工');
      await tester.pumpAndSettle();
      await tap('员工甲');
      await tap('员工乙');
      await tap('下一步');
      await tap('青禾文创');
      await tap('员工（2 人）');
      expect(find.textContaining('特效与长镜头制作组'), findsNWidgets(2));
      expect(find.text('全部字段'), findsOneWidget);
      expect(find.textContaining('公司时区'), findsOneWidget);
      if(width==390) {
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        await tap('全公司客户');
        await tap('全部字段');
        await tap('客户名称');
      }
      await tap('保存授权');
      final grants=backend.requestsFor('PUT','/crm/grants').single.jsonBody['grants'] as List;
      expect(grants,hasLength(2));
      for (final row in grants) {
        expect(row['customerId'],width==320?'c1':null);
        expect(row['fieldKey'],width==320?null:'name');
      }
      expect(tester.takeException(),isNull);
    });
  }

  testWidgets('grant flow keeps employee and customer choices across steps', (
    tester,
  ) async {
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/customers',
      (_) => FakeResponse({
        'items': [
          {
            'id': 'c1',
            'name': '青禾文创',
            'kind': 'company',
            'phone': '01012345678',
          },
          {
            'id': 'c2',
            'name': '青禾文创',
            'kind': 'company',
            'phone': '01087654321',
          },
        ],
      }),
    );
    backend.on(
      'GET',
      '/crm/grants',
      (_) => FakeResponse({
      'employees': [
          {
            'id': 'u1',
            'displayName': '亚里士多德',
            'departmentName': '制作部',
            'teamName': '原画组',
          },
        ],
        'customers': [
          {'id': 'c1', 'name': '青禾文创', 'kind': 'company'},
      ],
        'sources': [],
        'profileFields': [
        {'key': 'name', 'label': '客户名称'},
        ],
        'contactFields': [],
        'items': [],
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(role: 'founder'),
    );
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
    await tester.tap(find.text('员工（1 人）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('亚里士多德'), findsWidgets);
    expect(find.textContaining('青禾文创'), findsWidgets);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(
            find.ancestor(
              of: find.textContaining('01012345678'),
              matching: find.byType(ListTile),
            ),
          )
          .selected,
      isTrue,
    );
  });

  testWidgets(
    'bulk grants share scope and multiple actions and supplement names',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/customers',
        (_) => FakeResponse({
          'items': [
            {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
          ],
        }),
      );
      backend.on(
        'GET',
        '/crm/grants',
        (_) => FakeResponse({
          'employees': [
            {'id': 'u1', 'displayName': '员工甲', 'teamName': '原画组'},
            {'id': 'u2', 'displayName': '员工乙', 'teamName': '分镜组'},
            {'id': 'u3', 'displayName': '员工丙', 'teamName': '合成组'},
          ],
          'items': [],
        }),
      );
      backend.on('PUT', '/crm/grants', (_) => FakeResponse({}));
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(wrapWithScope(container, const CrmGrantsView()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '员工');
      await tester.pumpAndSettle();
      for (final name in ['员工甲', '员工乙', '员工丙']) {
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('客户甲'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('跟进日志').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('新增'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存授权'));
      await tester.pumpAndSettle();
      expect(backend.requestsFor('PUT', '/crm/grants'), isEmpty);
      await tester.tap(find.text('同时授予客户名称查看权'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存授权'));
      await tester.pumpAndSettle();
      final grants =
          backend.requestsFor('PUT', '/crm/grants').single.jsonBody['grants']
              as List;
      expect(grants.length, 9);
      for (final id in ['u1', 'u2', 'u3']) {
        final rows = grants
            .where((grant) => grant['employeeId'] == id)
            .toList();
        expect(rows.every((grant) => grant['customerId'] == 'c1'), isTrue);
        expect(
          rows
              .where((grant) => grant['category'] == 'follow_up')
              .map((grant) => grant['action']),
          ['read', 'create'],
        );
        expect(
          rows.singleWhere(
            (grant) => grant['category'] == 'profile',
          )['supplementName'],
          isTrue,
        );
      }
    },
  );

  testWidgets(
    'current grants filter employee IDs and preserve picker tree order',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/grants',
        (_) => FakeResponse({
          'employees': [
            {
              'id': 'u1',
              'displayName': '同名员工',
              'departmentName': '制作部',
              'teamName': '原画组',
            },
            {
              'id': 'u2',
              'displayName': '同名员工',
              'departmentName': '策划部',
              'teamName': '研究组',
            },
            {
              'id': 'u3',
              'displayName': '其他员工',
              'departmentName': '制作部',
              'teamName': '分镜组',
            },
          ],
          'profileFields': [
            {'key': 'name', 'label': '客户名称'},
          ],
          'items': [
            for (final (id, employee, customer) in [
              ('g2', 'u2', '客户甲'),
              ('g1', 'u1', '客户甲'),
              ('g3', 'u3', '客户乙'),
            ])
              {
                'id': id,
                'employeeId': employee,
                'customerName': customer,
                'category': 'profile',
                'fieldKey': 'name',
                'action': 'read',
                'active': true,
              },
          ],
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmGrantsView(current: true)),
      );
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('crm-grant-employee-u1'));
      final last = find.byKey(const ValueKey('crm-grant-employee-u2'));
      expect(
        tester.getTopLeft(first).dy,
        lessThan(tester.getTopLeft(find.textContaining('其他员工 · 制作部')).dy),
      );
      expect(
        tester.getTopLeft(find.textContaining('其他员工 · 制作部')).dy,
        lessThan(tester.getTopLeft(last).dy),
      );
      await tester.tap(find.text('按员工筛选'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '搜索员工'), '原画组');
      await tester.pumpAndSettle();
      await tester.tap(find.text('同名员工').last);
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(last, findsNothing);
      expect(find.textContaining('客户乙'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, '搜索员工'), '研究组');
      await tester.pumpAndSettle();
      await tester.tap(find.text('同名员工').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '按客户筛选'), '客户甲');
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(last, findsOneWidget);
      expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(last).dy));
      await tester.enterText(find.widgetWithText(TextField, '按客户筛选'), '客户乙');
      await tester.pumpAndSettle();
      expect(find.text('暂无当前生效授权'), findsOneWidget);
    },
  );

  testWidgets('grant pickers submit and display company time as UTC instants', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/customers',
      (_) => FakeResponse({
        'items': [
          {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
        ],
      }),
    );
    backend.on(
      'GET',
      '/crm/grants',
      (_) => FakeResponse({
        'employees': [
          {'id': 'u1', 'displayName': '员工甲'},
        ],
        'customers': [
      {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
        ],
        'sources': [
          {
            'key': 'store',
            'name': '商城',
            'fields': [
              {'key': 'paid_amount', 'label': '实付金额'},
            ],
          },
        ],
      }),
    );
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({'entryVisible': true, 'founder': true}),
    );
    backend.on('PUT', '/crm/grants', (_) => FakeResponse({}));
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(role: 'founder'),
    );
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
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
        .onDateChanged(DateTime(day.year, day.month, day.day));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final time = tester
          .widget<TimePickerDialog>(find.byType(TimePickerDialog))
          .initialTime;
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

  testWidgets(
    'mounted active grants show custom labels and clear expired entries',
    (tester) async {
    final backend = FakeBackend();
    var refresh = false;
    final updated = Completer<FakeResponse>();
      backend.on(
        'GET',
        '/crm/grants',
        (_) => refresh
            ? updated.future
            : FakeResponse({
      'serverNow': '2026-12-10T08:00:00Z',
                'sources': [
                  {
                    'key': 'store',
                    'name': '商城',
                    'fields': [
                      {'key': 'col_abc123', 'label': '实付金额'},
                    ],
                  },
                ],
                'items': [
                  {
                    'id': 'g1',
                    'employeeName': '员工甲',
                    'customerName': '客户甲',
                    'category': 'source',
                    'sourceKey': 'store',
                    'fieldKey': 'col_abc123',
                    'active': true,
                    'action': 'read',
                    'effectiveFrom': '2026-12-10T07:00:00Z',
                    'expiresAt': '2026-12-10T08:00:01Z',
                  },
                ],
              }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmGrantsView(current: true)),
      );
    await tester.pumpAndSettle();
    expect(find.textContaining('实付金额'), findsOneWidget);
    expect(find.textContaining('col_abc123'), findsNothing);
    final zone = container.read(companyTimeZoneProvider);
      expect(
        find.textContaining(zone.formatDateTime(DateTime.utc(2026, 12, 10, 7))),
        findsOneWidget,
      );
    refresh = true;
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('实付金额'), findsNothing);
    updated.complete(FakeResponse({'items': []}));
    await tester.pumpAndSettle();
    expect(find.text('暂无当前生效授权'), findsOneWidget);
    },
  );

  testWidgets(
    'current grants remove a dependent after its name grant is revoked',
    (tester) async {
    final backend = FakeBackend();
    var revoked = false;
    backend.on('GET', '/crm/grants', (request) {
      expect(request.query['activeOnly'], 'true');
      return FakeResponse({
          'profileFields': [
            {'key': 'name', 'label': '客户名称'},
          ],
          'contactFields': [
            {'key': 'phone', 'label': '联系电话'},
          ],
          'items': revoked
              ? []
              : [
                  for (final (id, category, field) in [
                    ('g1', 'profile', 'name'),
                    ('g2', 'contact', 'phone'),
                  ])
                    {
                      'id': id,
                      'employeeName': '员工甲',
                      'customerName': '客户甲',
                      'category': category,
                      'fieldKey': field,
                      'active': true,
                      'action': 'read',
                    },
        ],
      });
    });
    backend.on('DELETE', '/crm/grants/g1', (_) {
      revoked = true;
      return FakeResponse({'revoked': true});
    });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmGrantsView(current: true)),
      );
    await tester.pumpAndSettle();
    expect(find.textContaining('联系电话'), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.ancestor(of: find.textContaining('客户名称 · 查看'), matching: find.byType(ListTile)),
      matching: find.byTooltip('撤销'),
    ));
    await tester.pumpAndSettle();
    expect(revoked, isTrue);
    expect(find.textContaining('联系电话'), findsNothing);
    expect(find.text('暂无当前生效授权'), findsOneWidget);
    },
  );

  testWidgets(
    'customer home keeps create in the title bar and grant actions in More',
    (tester) async {
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({'entryVisible': true, 'founder': true}),
      );
      backend.on(
        'GET',
        '/crm/customers',
        (_) => FakeResponse({
      'items': [
            {
              'id': 'c1',
              'name': '客户甲',
              'kind': 'company',
              'phone': '13800000000',
              'email': 'customer@example.test',
            },
      ],
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
    addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmWorkspacePage()),
      );
    await tester.pumpAndSettle();
    expect(find.byTooltip('新建客户'), findsOneWidget);
    expect(find.byTooltip('更多'), findsOneWidget);
    expect(find.text('给予授权'), findsNothing);
    expect(find.text('当前生效授权'), findsNothing);
    expect(find.text('刷新'), findsNothing);
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsOneWidget);
      expect(
        tester
            .widget<SegmentedButton<String>>(
              find.byType(SegmentedButton<String>),
            )
            .expandedInsets,
        EdgeInsets.zero,
      );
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
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('给予授权'), findsOneWidget);
    expect(find.text('当前生效授权'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);
    },
  );

  for (final (field, label, value, hiddenLabel) in [
    ('phone', '电话', '13800009901', '邮箱'),
    ('email', '邮箱', null, '电话'),
  ]) {
    testWidgets('authorized profile $field renders without customer kind', (
      tester,
    ) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({
        ...secondaryAccess([]),
        'grants': [
          for (final key in ['name', field])
              {
                'category': 'profile',
                'action': 'read',
                'fieldKey': key,
                'customerId': 'c1',
              },
        ],
        }),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '林舟', field: value}),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text(value ?? '未设置'), findsOneWidget);
      expect(find.text('客户类型'), findsNothing);
      expect(find.text(hiddenLabel), findsNothing);
    });
  }

  testWidgets('name plus follow-up read hides unapproved fields and sections', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({
        'entryVisible': true,
        'founder': false,
        'customerScope': {
          'all': false,
          'customerIds': ['c1'],
        },
      'grants': [
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'customerId': 'c1',
          },
          {
            'category': 'follow_up',
            'action': 'read',
            'collection': true,
            'customerId': 'c1',
          },
        ],
      }),
    );
    backend.on(
      'GET',
      '/crm/customers/c1',
      (_) => FakeResponse({
        'id': 'c1',
        'name': '林舟',
        'kind': 'personal',
        'phone': '13800009901',
        'email': 'linzhou@example.test',
        'profileSource': '演示来源',
        'remarks': '演示备注',
        'createdAt': '2026-12-10T00:00:00Z',
        'serviceNeed': '历史服务需求',
        'contacts': [],
        'taskReadable': true,
        'tasks': [
          {'taskId': 't1', 'title': '隐藏的任务', 'executionState': 'doing'},
        ],
        'sources': [
          {
            'sourceKey': 'store',
            'name': '商城',
            'details': [
              {
                'id': 'd1',
                'fields': {'goods_info': '隐藏商品'},
              },
            ],
          },
        ],
        'followUpReadable': true,
        'followUps': [],
      }),
    );
    backend.on(
      'GET',
      '/crm/customers/c1/follow-ups',
      (_) => FakeResponse({'items': [], 'total': 0}),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
    );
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

  testWidgets(
    'authorized empty fields show not set and timestamps use company time',
    (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({'entryVisible': true, 'founder': true}),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '林舟',
          'kind': 'personal',
          'phone': null,
          'email': '',
          'profileSource': null,
          'remarks': '',
          'createdAt': '2026-12-10T00:00:00Z',
          'serviceNeed': '历史服务需求',
          'contacts': [],
          'sources': [],
      'taskReadable': true,
          'tasks': [
            {
              'taskId': 't1',
              'title': '回访',
              'executionState': 'doing',
              'dueAt': '2026-12-11T02:00:00Z',
            },
          ],
      'followUpReadable': true,
          'followUps': [
            {
              'body': '日志一',
              'authorName': '员工甲',
              'createdAt': '2026-12-10T01:30:00Z',
            },
          ],
        }),
      );
      backend.on(
        'GET',
        '/crm/customers/c1/follow-ups',
        (_) => FakeResponse({
          'items': [
            {
              'id': 'f1',
              'body': '日志一',
              'authorName': '员工甲',
              'createdAt': '2026-12-10T01:30:00Z',
            },
          ],
          'total': 1,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
    addTearDown(container.dispose);
    final zone = container.read(companyTimeZoneProvider);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
    await tester.pumpAndSettle();
    expect(find.text('未设置'), findsWidgets);
    expect(find.text('电话'), findsWidgets);
    expect(find.text('来源'), findsOneWidget);
    expect(find.text('备注'), findsOneWidget);
      expect(
        find.text(zone.formatDateTime(DateTime.utc(2026, 12, 10))),
        findsOneWidget,
      );
    await tester.scrollUntilVisible(find.text('回访'), 400);
      expect(
        find.textContaining(zone.formatDateTime(DateTime.utc(2026, 12, 11, 2))),
        findsOneWidget,
      );
    await tester.scrollUntilVisible(find.text('日志一'), 400);
      expect(
        find.textContaining(
          zone.formatDateTime(DateTime.utc(2026, 12, 10, 1, 30)),
        ),
        findsOneWidget,
      );
    expect(find.text('服务需求'), findsNothing);
    },
  );

  testWidgets('edit draft survives polling and is removed on account switch', (
    tester,
  ) async {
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
    backend.on(
      'GET',
      '/crm/customers/c1',
      (_) => FakeResponse({
        'id': 'c1',
        'name': '青禾文创',
        'kind': 'company',
        'rowVersion': 1,
      'readableProfileFields': [
          'kind',
          'name',
          'phone',
          'email',
          'profileSource',
          'remarks',
          'createdAt',
      ],
        'phone': '021-55550001',
        'email': '',
        'profileSource': '',
        'remarks': '',
        'contacts': [],
        'sources': [],
      }),
    );
    backend.on(
      'GET',
      '/crm/customers/c1/follow-ups',
      (_) => FakeResponse({'items': [], 'total': 0}),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(role: 'founder'),
      accountEpoch: () => epoch,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
    );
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

  testWidgets(
    'grant saves refuse a missing name dependency and include it when selected',
    (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/customers',
        (_) => FakeResponse({
          'items': [
            {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
          ],
        }),
      );
      backend.on(
        'GET',
        '/crm/grants',
        (_) => FakeResponse({
          'employees': [
            {'id': 'u1', 'displayName': '员工甲'},
          ],
          'customers': [
      {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
          ],
          'sources': [],
          'profileFields': [
        {'key': 'name', 'label': '客户名称'},
        {'key': 'kind', 'label': '客户类型'},
          ],
          'contactFields': [],
          'items': [],
        }),
      );
    backend.on('PUT', '/crm/grants', (_) => FakeResponse({'items': []}));
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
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
      expect(find.textContaining('请同时授予覆盖同一客户范围和期限的客户名称查看权'), findsOneWidget);
    await tester.ensureVisible(find.text('同时授予客户名称查看权'));
    await tester.tap(find.text('同时授予客户名称查看权'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存授权'));
    await tester.tap(find.text('保存授权'));
    await tester.pumpAndSettle();
    final payload = backend.requestsFor('PUT', '/crm/grants').single.jsonBody;
    final grants = payload['grants']! as List;
      expect(
        grants.map((grant) => grant['fieldKey']),
        containsAll(['name', 'kind']),
      );
    expect(grants.every((grant) => grant['category'] == 'profile'), isTrue);
    },
  );

  testWidgets('failed grant save can be retried with the same operation key', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    var puts = 0;
    backend.on(
      'GET',
      '/crm/customers',
      (_) => FakeResponse({
        'items': [
      {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
        ],
      }),
    );
    backend.on(
      'GET',
      '/crm/grants',
      (_) => FakeResponse({
        'employees': [
          {'id': 'u1', 'displayName': '员工甲'},
        ],
        'customers': [
          {'id': 'c1', 'name': '客户甲', 'kind': 'company'},
        ],
        'sources': [],
        'profileFields': [
          {'key': 'name', 'label': '客户名称'},
        ],
        'contactFields': [],
        'items': [],
      }),
    );
    backend.on('PUT', '/crm/grants', (_) {
      puts++;
      return puts == 1
          ? FakeResponse({
              'code': 'SERVER_ERROR',
              'message': '服务暂时不可用',
            }, status: 500)
          : FakeResponse({'items': []});
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(role: 'founder'),
    );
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
    expect(
      writes.last.headers['Idempotency-Key'],
      writes.first.headers['Idempotency-Key'],
    );
  });

  testWidgets('grant options show a retry after a load failure', (
    tester,
  ) async {
    final backend = FakeBackend();
    var loads = 0;
    backend.on('GET', '/crm/grants', (_) {
      loads++;
      return loads == 1
          ? FakeResponse({
              'code': 'SERVER_ERROR',
              'message': '服务暂时不可用',
            }, status: 500)
          : FakeResponse({
              'employees': [
                {'id': 'u1', 'displayName': '员工甲'},
              ],
              'customers': [],
              'sources': [],
              'profileFields': [],
              'contactFields': [],
              'items': [],
            });
    });
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(role: 'founder'),
    );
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

  testWidgets('repeated permission polls keep the customer list in place', (
    tester,
  ) async {
    final backend = FakeBackend();
    var summaryLoads = 0;
    backend.on('GET', '/crm/summary', (_) {
      summaryLoads++;
      return FakeResponse({
        'entryVisible': true,
        'founder': false,
        'customerScope': {'all': true},
        'grants': [
          {
            'category': 'profile',
            'action': 'read',
            'fieldKey': 'name',
            'allCustomers': true,
          },
        ],
      });
    });
    backend.on(
      'GET',
      '/crm/customers',
      (_) => FakeResponse({
        'items': [
          {'id': 'c1', 'name': '客户甲'},
        ],
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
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

  testWidgets('failed permission recheck removes stale rows and offers retry', (
    tester,
  ) async {
    final backend = FakeBackend();
    var fail = false;
    backend.on(
      'GET',
      '/crm/summary',
      (_) => fail
          ? FakeResponse({
              'code': 'SERVER_ERROR',
              'message': '权限校验失败',
            }, status: 500)
        : FakeResponse({
              'entryVisible': true,
              'founder': false,
              'customerScope': {'all': true},
              'grants': [
                {
                  'category': 'profile',
                  'action': 'read',
                  'fieldKey': 'name',
                  'allCustomers': true,
                },
              ],
            }),
    );
    backend.on(
      'GET',
      '/crm/customers',
      (_) => FakeResponse({
        'items': [
          {'id': 'c1', 'name': '客户甲'},
        ],
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
    );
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

  testWidgets(
    'founder adds company contacts and switches the selected contact by id',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      final contacts = <Map<String, Object?>>[];
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({'entryVisible': true, 'founder': true}),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '青禾文创',
          'kind': 'company',
          'rowVersion': 1,
          'contacts': contacts,
        }),
      );
      backend.on(
        'GET',
        '/crm/customers/c1/follow-ups',
        (_) => FakeResponse({'items': [], 'total': 0}),
      );
      var nextId = 0;
      backend.on('POST', '/crm/customers/c1/contacts', (request) {
        final input = request.jsonBody;
        final id = 'co-${++nextId}';
        contacts.add({
          'id': id,
          'name': input['name'],
          'title': null,
          'phone': input['phone'],
          'email': input['email'],
          'rowVersion': 1,
        });
        return FakeResponse({
          'id': id,
          'customerId': 'c1',
          'rowVersion': 1,
          'updated': true,
        });
      });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(role: 'founder'),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂无联系人'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('crm-add-contact')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('请输入联系人姓名'), findsOneWidget);
      expect(
        backend.requestsFor('POST', '/crm/customers/c1/contacts'),
        isEmpty,
      );
      await tester.enterText(
        find.byKey(const ValueKey('crm-contact-name')),
        '李新',
      );
      await tester.enterText(find.byKey(const ValueKey('crm-contact-phone')),'abc');
      await tester.enterText(find.byKey(const ValueKey('crm-contact-email')),'a@@b');
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text(phoneError),findsOneWidget);
      expect(find.text(emailError),findsOneWidget);
      expect(backend.requestsFor('POST','/crm/customers/c1/contacts'),isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('crm-contact-phone')),
        '13900001111',
      );
      await tester.enterText(
        find.byKey(const ValueKey('crm-contact-email')),
        'li@example.test',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        backend
            .requestsFor('POST', '/crm/customers/c1/contacts')
            .single
            .jsonBody,
        {'name': '李新', 'phone': '13900001111', 'email': 'li@example.test'},
      );
      expect(find.byKey(const ValueKey('crm-contact-co-1')), findsOneWidget);
      expect(find.text('李新'), findsOneWidget);
      expect(find.text('13900001111'), findsOneWidget);
      expect(find.text('li@example.test'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('crm-add-contact')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('crm-contact-name')),
        '王老师',
      );
      await tester.enterText(
        find.byKey(const ValueKey('crm-contact-phone')),
        '13900002222',
      );
      await tester.enterText(
        find.byKey(const ValueKey('crm-contact-email')),
        'wang@example.test',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crm-contact-co-2')), findsOneWidget);
      expect(find.text('王老师'), findsOneWidget);
      expect(find.text('13900002222'), findsOneWidget);
      expect(find.text('13900001111'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('crm-contact-co-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('李新').last);
      await tester.pumpAndSettle();
      expect(find.text('13900001111'), findsOneWidget);
      expect(find.text('13900002222'), findsNothing);
    },
  );

  testWidgets(
    'ordinary employee does not get the company contact add control',
    (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(secondaryAccess(['contact'])),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({
          'id': 'c1',
          'name': '青禾文创',
          'kind': 'company',
          'contacts': [
            {'id': 'co1', 'name': '王老师', 'phone': '13800000000'},
          ],
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('王老师'), findsOneWidget);
      expect(find.byKey(const ValueKey('crm-add-contact')), findsNothing);
      expect(find.text('新增联系人'), findsNothing);
      expect(
        backend.requestsFor('POST', '/crm/customers/c1/contacts'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'inline timeline pages twelve follow-ups as stable 5+5+2 batches',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse({...storeAccess(crmStoreSampleFields),'grants':[
            ...storeAccess(crmStoreSampleFields)['grants'] as List,
            ...secondaryAccess(['follow_up'])['grants'] as List,
          ]}),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '客户甲', 'contacts': [],'storeReadableFields':crmStoreSampleFields,'storeSummary':crmStoreSampleSummary()}),
      );
      final rows = [
        for (var i = 12; i >= 1; i--)
          {
            'id': 'f$i',
            'body': '第 $i 条跟进',
            'authorName': '员工甲',
            'createdAt': '2026-12-${i.toString().padLeft(2, '0')}T00:00:00Z',
          },
      ];
      backend.on('GET', '/crm/customers/c1/follow-ups', (request) {
        final limit = int.parse(request.query['limit'].toString());
        final offset = int.parse(request.query['offset'].toString());
        return FakeResponse({
          'items': rows.skip(offset).take(limit).toList(),
          'total': rows.length,
        });
      });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      List<String> offsets() => backend
          .requestsFor('GET', '/crm/customers/c1/follow-ups')
          .map((request) => request.query['offset'].toString())
          .toList();
      int loadedEntries() => tester
          .widgetList(
            find.byWidgetPredicate((widget) {
              final key = widget.key;
              return key is ValueKey<String> &&
                  RegExp(r'^crm-follow-up-f\d+$').hasMatch(key.value);
            }),
          )
          .length;

      expect(offsets(), ['0']);
      expect(loadedEntries(), 5);
      expect(find.text('第 7 条跟进'), findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(offsets(), ['0', '5']);
      expect(loadedEntries(), 10);
      await tester.drag(find.byType(ListView),const Offset(0,3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('额外信息'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收起'));
      await tester.pumpAndSettle();
      expect(offsets(),['0','5']);
      expect(loadedEntries(),10);
      expect(find.text('第 2 条跟进'), findsNothing);
      final firstBoundary = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-f8')),
      );
      final secondBoundary = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-f7')),
      );
      expect(firstBoundary.bottom, closeTo(secondBoundary.top, 0.01));

      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(offsets(), ['0', '5', '10']);
      expect(loadedEntries(), 12);
      expect(find.text('第 1 条跟进'), findsOneWidget);
      expect(find.text('没有更早的记录了'), findsOneWidget);
    },
  );

  testWidgets(
    'timeline retries a failed older page after a concurrent new log and refresh shows it',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(secondaryAccess(['follow_up'])),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '客户甲', 'contacts': []}),
      );
      final rows = [
        for (var i = 12; i >= 1; i--)
          {
            'id': 'f$i',
            'body': '第 $i 条跟进',
            'authorName': '员工甲',
            'createdAt': '2026-12-${i.toString().padLeft(2, '0')}T00:00:00Z',
          },
      ];
      var failNext = true;
      backend.on('GET', '/crm/customers/c1/follow-ups', (request) {
        final limit = int.parse(request.query['limit'].toString());
        final offset = int.parse(request.query['offset'].toString());
        if (offset == 5 && failNext) {
          failNext = false;
          return FakeResponse({
            'code': 'SERVER_ERROR',
            'message': '服务暂时不可用',
          }, status: 500);
        }
        return FakeResponse({
          'items': rows.skip(offset).take(limit).toList(),
          'total': rows.length,
        });
      });
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      int loadedEntries() => tester
          .widgetList(
            find.byWidgetPredicate((widget) {
              final key = widget.key;
              return key is ValueKey<String> &&
                  RegExp(r'^crm-follow-up-f\d+$').hasMatch(key.value);
            }),
          )
          .length;

      rows.insert(0, {
        'id': 'f13',
        'body': '并发新增跟进',
        'authorName': '员工乙',
        'createdAt': '2026-12-13T00:00:00Z',
      });
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(loadedEntries(), 5);
      expect(find.text('第 8 条跟进'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('加载失败'), findsNothing);
      expect(loadedEntries(), 9);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(loadedEntries(), 12);
      expect(find.text('并发新增跟进'), findsNothing);

      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      unawaited(refresh.onRefresh());
      await tester.pump();
      await tester.pumpAndSettle();
      expect(loadedEntries(), 5);
      expect(find.text('并发新增跟进'), findsOneWidget);
      expect(
        backend
            .requestsFor('GET', '/crm/customers/c1/follow-ups')
            .last
            .query['offset']
            .toString(),
        '0',
      );
    },
  );

  testWidgets(
    'long follow-up bodies expand independently and keep a continuous timeline',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(secondaryAccess(['follow_up'])),
      );
      backend.on(
        'GET',
        '/crm/customers/c1',
        (_) => FakeResponse({'id': 'c1', 'name': '客户甲', 'contacts': []}),
      );
      final longBody = List.filled(24, '这是一段很长的跟进正文。').join();
      backend.on(
        'GET',
        '/crm/customers/c1/follow-ups',
        (_) => FakeResponse({
          'items': [
            {
              'id': 'long',
              'body': longBody,
              'authorName': '员工甲',
              'createdAt': '2026-12-12T00:00:00Z',
            },
            {
              'id': 'short',
              'body': '简短跟进',
              'authorName': '员工乙',
              'createdAt': '2026-12-11T00:00:00Z',
            },
          ],
          'total': 2,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('crm-follow-up-toggle-long')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('crm-follow-up-toggle-short')),
        findsNothing,
      );
      expect(tester.widget<Text>(find.text(longBody)).maxLines, 2);
      expect(tester.widget<Text>(find.text('简短跟进')).maxLines, 2);
      final lineBefore = tester
          .getSize(find.byKey(const ValueKey('crm-follow-up-line-long')))
          .height;
      await tester.tap(find.byKey(const ValueKey('crm-follow-up-toggle-long')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(longBody)).maxLines, isNull);
      expect(tester.widget<Text>(find.text('简短跟进')).maxLines, 2);
      final lineAfter = tester
          .getSize(find.byKey(const ValueKey('crm-follow-up-line-long')))
          .height;
      expect(lineAfter, greaterThan(lineBefore));
      final first = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-long')),
      );
      final second = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-short')),
      );
      expect(first.bottom, closeTo(second.top, 0.01));
      await tester.tap(find.byKey(const ValueKey('crm-follow-up-toggle-long')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(longBody)).maxLines, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow large-text timeline stays aligned after expanding a long body',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/crm/summary',
        (_) => FakeResponse(secondaryAccess(['follow_up'])),
      );
      final longBody = List.filled(18, '窄屏大字体正文。').join();
      backend.on(
        'GET',
        '/crm/customers/c1/follow-ups',
        (_) => FakeResponse({
          'items': [
            {
              'id': 'long',
              'body': longBody,
              'authorName': '员工甲',
              'createdAt': '2026-12-12T00:00:00Z',
            },
            {
              'id': 'short',
              'body': '短正文',
              'authorName': '员工乙',
              'createdAt': '2026-12-11T00:00:00Z',
            },
          ],
          'total': 2,
        }),
      );
      final container = buildTestContainer(
        backend: backend,
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        wrapWithScope(
          container,
          const Material(
            child: CrmAccessView(
              access: (customerId: 'c1', category: 'follow_up', action: 'read'),
              title: '跟进日志',
              child: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: CrmFollowUpTimeline(customerId: 'c1'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final shortBefore = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-short')),
      );
      final longBefore = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-long')),
      );
      expect(longBefore.bottom, closeTo(shortBefore.top, 0.01));
      expect(
        find.byKey(const ValueKey('crm-follow-up-toggle-long')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('crm-follow-up-toggle-long')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final longAfter = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-long')),
      );
      final shortAfter = tester.getRect(
        find.byKey(const ValueKey('crm-follow-up-line-short')),
      );
      expect(longAfter.height, greaterThan(longBefore.height));
      expect(longAfter.bottom, closeTo(shortAfter.top, 0.01));
      expect(tester.widget<Text>(find.text(longBody)).maxLines, isNull);
      expect(tester.widget<Text>(find.text('短正文')).maxLines, 2);
    },
  );

  testWidgets('a late follow-up page cannot restore a revoked timeline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    var categories = ['follow_up'];
    backend.on('GET', '/crm/summary', (_) => FakeResponse(secondaryAccess(categories)));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '客户甲', 'contacts': [],
    }));
    final gate = Completer<FakeResponse>();
    var hold = false;
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return FakeResponse({
        'items': [
          for (var i = 5; i >= 1; i--)
            {'id': 'f$i', 'body': '第 $i 条跟进', 'authorName': '员工甲',
              'createdAt': '2026-12-0${i}T00:00:00Z'},
        ],
        'total': 10,
      });
    });
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('第 5 条跟进'), findsOneWidget);
    hold = true;
    unawaited(tester.state<CrmFollowUpTimelineState>(
      find.byType(CrmFollowUpTimeline),
    ).loadMore());
    await tester.pump();
    categories = [];
    container.invalidate(crmSummaryProvider);
    await tester.pumpAndSettle();
    expect(find.text('跟进日志'), findsNothing);
    gate.complete(FakeResponse({
      'items': [{'id': 'late', 'body': '迟到的日志', 'authorName': '员工乙',
        'createdAt': '2026-12-01T00:00:00Z'}],
      'total': 10,
    }));
    await tester.pumpAndSettle();
    expect(find.text('迟到的日志'), findsNothing);
    expect(find.text('跟进日志'), findsNothing);
  });

  testWidgets('a late follow-up page cannot restore the previous account timeline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = FakeBackend();
    var epoch = 1;
    backend.on('GET', '/crm/summary', (_) => FakeResponse(
      epoch == 1 ? secondaryAccess(['follow_up']) : secondaryAccess([]),
    ));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '客户甲', 'contacts': [],
    }));
    final gate = Completer<FakeResponse>();
    var hold = false;
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) {
      if (hold) {
        hold = false;
        return gate.future;
      }
      return FakeResponse({
        'items': [
          for (var i = 5; i >= 1; i--)
            {'id': 'f$i', 'body': '第 $i 条跟进', 'authorName': '员工甲',
              'createdAt': '2026-12-0${i}T00:00:00Z'},
        ],
        'total': 10,
      });
    });
    final container = buildTestContainer(
      backend: backend, user: employeeUser(), accountEpoch: () => epoch);
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('第 5 条跟进'), findsOneWidget);
    hold = true;
    unawaited(tester.state<CrmFollowUpTimelineState>(
      find.byType(CrmFollowUpTimeline),
    ).loadMore());
    await tester.pump();
    epoch = 2;
    container.invalidate(accountEpochProvider);
    await tester.pumpAndSettle();
    expect(find.text('跟进日志'), findsNothing);
    gate.complete(FakeResponse({
      'items': [{'id': 'late', 'body': '旧账号迟到的日志', 'authorName': '员工乙',
        'createdAt': '2026-12-01T00:00:00Z'}],
      'total': 10,
    }));
    await tester.pumpAndSettle();
    expect(find.text('旧账号迟到的日志'), findsNothing);
    expect(find.text('跟进日志'), findsNothing);
  });

  testWidgets('create-only follow-up permission submits without reading the timeline', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/crm/summary', (_) => FakeResponse({
      'entryVisible': true,
      'customerScope': {'all': false, 'customerIds': ['c1']},
      'grants': [
        {'category': 'profile', 'action': 'read', 'fieldKey': 'name', 'customerId': 'c1'},
        {'category': 'follow_up', 'action': 'create', 'collection': true, 'customerId': 'c1'},
      ],
    }));
    backend.on('GET', '/crm/customers/c1', (_) => FakeResponse({
      'id': 'c1', 'name': '客户甲', 'contacts': [],
    }));
    backend.on('GET', '/crm/customers/c1/follow-ups', (_) => FakeResponse({'items': [], 'total': 0}));
    backend.on('POST', '/crm/customers/c1/follow-ups', (_) => FakeResponse({'created': true}));
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    await tester.pumpWidget(wrapWithScope(container, const CrmCustomerPage(customerId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('跟进日志'), findsOneWidget);
    expect(find.text('新增跟进'), findsOneWidget);
    expect(find.byType(CrmFollowUpTimeline), findsNothing);
    expect(backend.requestsFor('GET', '/crm/customers/c1/follow-ups'), isEmpty);

    await tester.tap(find.text('新增跟进'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '只有新增权的跟进');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('跟进日志已保存'), findsOneWidget);
    expect(backend.requestsFor('POST', '/crm/customers/c1/follow-ups'), hasLength(1));
    expect(backend.requestsFor('GET', '/crm/customers/c1/follow-ups'), isEmpty);
    expect(find.text('只有新增权的跟进'), findsNothing);
  });
}
