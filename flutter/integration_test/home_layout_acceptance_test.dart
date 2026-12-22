import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pandora_employee/app.dart';
import 'package:pandora_employee/core/company/company_date.dart';
import 'package:pandora_employee/core/company/workspace_clock.dart';
import 'package:pandora_employee/core/widgets/common.dart';
import 'package:pandora_employee/features/daily_items/presentation/daily_items_day_page.dart';
import 'package:pandora_employee/core/session/credential_store.dart';
import 'package:pandora_employee/core/session/session_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/test_harness.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native home viewport and menu layout', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/home',
      (_) => FakeResponse({
        'companyItems': [
          {'id': 'c1', 'body': '第一幕分镜评审\n确认镜头节奏与交付节点。'},
          {'id': 'c2', 'body': '角色设定定稿'},
        ],
        'assignedTasks': [],
        'businessDate': '2026-11-10',
      }),
    );
    backend.on(
      'GET',
      '/daily-items',
      (_) => FakeResponse({
        'items': [
          {
            'id': 'd1',
            'body': '确认交付清单',
            'startDate': '2026-11-10',
            'endDate': '2026-11-11',
            'completed': false,
            'rowVersion': 1,
          },
        ],
        'total': 1,
        'nextOffset': null,
        'businessDate': '2026-11-10',
        'organizationTimeZone': 'Asia/Shanghai',
      }),
    );
    backend.on(
      'GET',
      '/me/profile',
      (_) => FakeResponse({
        'id': 'u1',
        'displayName': '亚里士多德',
        'role': 'employee',
        'accountType': 'employee',
      }),
    );
    backend.on(
      'GET',
      '/crm/summary',
      (_) => FakeResponse({'entryVisible': false}),
    );
    for (final path in ['/tasks', '/work-logs', '/notifications']) {
      backend.on(
        'GET',
        path,
        (_) => FakeResponse({
          'items': [],
          'total': 0,
          'nextOffset': null,
          'nextCursor': null,
          'unreadCount': 0,
        }),
      );
    }
    backend.onPattern(
      'GET',
      RegExp(r'^/calendar/holidays/'),
      (_) => FakeResponse({'items': []}),
    );
    backend.on(
      'GET',
      '/analytics/task-summary',
      (_) => FakeResponse({
        'total': 0,
        'todo': 0,
        'doing': 0,
        'done': 0,
        'frozen': 0,
        'pendingComplete': 0,
        'overdue': 0,
        'priority': {'urgent': 0, 'high': 0, 'medium': 0, 'low': 0},
        'scope': 'self',
        'scopeLabel': '本人',
        'method': 'current_effective_tasks',
        'keywords': [],
      }),
    );
    final user = employeeUser();
    final session = SessionManager(
      api: FakeAuthGateway(user),
      store: MemoryCredentialStore(),
      clock: WorkspaceClock(now: () => DateTime.utc(2026, 11, 10, 4)),
    );
    await session.login(phone: user.phone!, password: 'fixture');
    final container = buildTestContainer(
      backend: backend,
      user: user,
      sessionManager: session,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      session.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PandoraApp(),
      ),
    );
    await tester.pumpAndSettle();
    if (Platform.isAndroid) {
      await binding.convertFlutterSurfaceToImage();
      await tester.pumpAndSettle();
    }
    final outer = find.byType(CustomScrollView);
    final section = find.byKey(const ValueKey('home-daily-items-section'));
    final dateScroll = find.byKey(const ValueKey('daily-calendar-scroll'));
    final nav = find.byType(NavigationBar);
    final outerPosition = tester
        .widget<CustomScrollView>(outer)
        .controller!
        .position;
    expect(
      tester.getRect(section).bottom,
      closeTo(tester.getRect(nav).top, .01),
    );
    await binding.takeScreenshot('home-initial');
    await tester.dragFrom(
      tester.getRect(outer).topLeft + const Offset(8, 80),
      const Offset(0, -650),
    );
    await tester.pumpAndSettle();
    expect(outerPosition.pixels, closeTo(outerPosition.maxScrollExtent, .01));
    expect(
      tester.getRect(dateScroll).bottom,
      closeTo(tester.getRect(nav).top, .01),
    );
    await binding.takeScreenshot('home-calendar-bottom');
    final inner = tester.widget<ScrollView>(dateScroll).controller!.position;
    final before = inner.pixels;
    await tester.drag(dateScroll, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(inner.pixels, greaterThan(before));
    await tester.tap(find.widgetWithText(TextButton, '今天'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '2026年10月'), findsOneWidget);
    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '今天'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('新建每日事项'));
    await tester.pumpAndSettle();
    expect(find.text('新建每日事项'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '今天'));
    await tester.pumpAndSettle();
    final day = find.byKey(const ValueKey('daily-day-2026-11-10'));
    await tester.tap(find.descendant(of: day, matching: find.text('10')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<DailyItemsDayPage>(find.byType(DailyItemsDayPage)).date,
      CompanyDate(2026, 11, 10),
    );
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('每日事项'), const Offset(0, 650));
    await tester.pumpAndSettle();
    expect(outerPosition.pixels, 0);
    for (final (tab, pageName) in [('公司', '日程'), ('日志', '日志'), ('统计', '统计')]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) => widget is PandoraPageMark && widget.pageName == pageName,
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('通知中心'));
    await tester.pumpAndSettle();
    expect(
      find.text('手机推送'),
      Platform.isAndroid ? findsOneWidget : findsNothing,
    );
    await binding.takeScreenshot('me-native');
    if (!Platform.isAndroid) {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.tap(find.text('首页'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('我的'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('手机推送'));
        await tester.pumpAndSettle();
        await binding.takeScreenshot('me-android-layout');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
    expect(tester.takeException(), isNull);
  });
}
