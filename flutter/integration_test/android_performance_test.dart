import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pandora_employee/app.dart';
import 'package:pandora_employee/core/company/company_time.dart';
import 'package:pandora_employee/core/company/workspace_clock.dart';
import 'package:pandora_employee/core/config/app_config.dart';
import 'package:pandora_employee/core/providers.dart';
import 'package:pandora_employee/core/router/app_router.dart';
import 'package:pandora_employee/core/session/secure_credential_store.dart';
import 'package:pandora_employee/core/session/session_manager.dart';
import 'package:pandora_employee/features/auth/data/auth_api.dart';
import 'package:pandora_employee/features/daily_items/presentation/daily_items_day_page.dart';
import 'package:pandora_employee/features/daily_items/presentation/daily_items_providers.dart';
import 'package:pandora_employee/features/home/presentation/home_providers.dart';
import 'package:pandora_employee/features/schedule/presentation/task_calendar_page.dart';

/// Real profile-mode widgets, real API, isolated test package and fixture account.
/// No phone credentials or bearer tokens are embedded in the build or report.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android profile large-data rendering and navigation', (
    tester,
  ) async {
    expect(
      kProfileMode,
      isTrue,
      reason: 'Debug frame timings are not performance evidence',
    );
    CompanyTimeZone.ensureInitialized();
    const apiUrl = 'http://127.0.0.1:18241/api/v1';
    final actions = <Map<String, Object?>>[];
    final rawFrames = <String, List<Map<String, int>>>{};
    final clock = WorkspaceClock();
    const config = AppConfig(apiBaseUrl: apiUrl, isDebug: true);
    final session = SessionManager(
      api: AuthApi(
        dio: Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 30),
            contentType: 'application/json',
          ),
        ),
        baseUrl: apiUrl,
      ),
      store: SecureCredentialStore(),
      clock: clock,
    );
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        workspaceClockProvider.overrideWithValue(clock),
        sessionManagerProvider.overrideWithValue(session),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      session.dispose();
    });

    Future<void> notify(String stage) async {
      final client = HttpClient();
      try {
        final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:18242/stage'),
        );
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode({'stage': stage}));
        final response = await request.close();
        expect(response.statusCode, 200);
        await response.drain<void>();
      } finally {
        client.close(force: true);
      }
    }

    Future<void> until(
      bool Function() condition,
      String label, {
      int seconds = 45,
    }) async {
      final watch = Stopwatch()..start();
      while (!condition()) {
        if (watch.elapsed > Duration(seconds: seconds))
          fail('Timed out: $label');
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
      final error = tester.takeException();
      if (error != null)
        throw TestFailure('Flutter error during $label: $error');
    }

    Future<void> timed(String name, Future<void> Function() work) async {
      final watch = Stopwatch()..start();
      await work();
      watch.stop();
      actions.add({'action': name, 'elapsed_us': watch.elapsedMicroseconds});
    }

    // Match production startup ordering: render a frame before platform storage.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('准备真机性能测试'))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await notify('login_read');
    // Only the disposable fixture account; password is the existing public test constant.
    await tester.runAsync(() async {
      await session.initialize().timeout(const Duration(seconds: 20));
      await notify('login_auth');
      await session
          .login(phone: '13900000001', password: 'Fixture@123456')
          .timeout(const Duration(seconds: 30));
    });
    await notify('login_complete');
    expect(session.state.isAuthenticated, isTrue);
    await timed('authenticated_home_data_ready', () async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const PandoraApp(),
        ),
      );
      await until(
        () => container.read(homeDataProvider).hasValue,
        'home API data',
      );
    });
    final today = clock.businessDate;
    final router = container.read(appRouterProvider);
    Future<void> day() async {
      router.go(AppRoutes.dailyItemDay(today.iso));
      await until(
        () =>
            find.byType(DailyItemsDayPage).evaluate().isNotEmpty &&
            container.read(dailyItemsProvider).windowFor(today)?.complete ==
                true,
        'daily list',
      );
      expect(container.read(dailyItemsProvider).itemsOn(today).length, 500);
      expect(find.text('共 500 项'), findsOneWidget);
    }

    Future<void> home() async {
      router.go(AppRoutes.home);
      await until(
        () =>
            find
                .byKey(const ValueKey('home-daily-items-section'))
                .evaluate()
                .isNotEmpty &&
            container.read(homeDataProvider).hasValue,
        'home page',
      );
    }

    await timed('first_daily_list_500_data_ready', day);
    await notify('warmup');
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, -400),
      1000,
    );
    await tester.pump(const Duration(milliseconds: 600));

    Future<void> measured(String name, Future<void> Function() work) async {
      await notify(name);
      final frames = <ui.FrameTiming>[];
      void collect(List<ui.FrameTiming> timings) => frames.addAll(timings);
      await binding.watchPerformance(() async {
        binding.addTimingsCallback(collect);
        try {
          await work();
          await tester.pump(const Duration(milliseconds: 1200));
        } finally {
          binding.removeTimingsCallback(collect);
        }
      }, reportKey: name);
      rawFrames[name] = [
        for (final frame in frames)
          {
            'build_us': frame.buildDuration.inMicroseconds,
            'raster_us': frame.rasterDuration.inMicroseconds,
            'total_us': frame.totalSpan.inMicroseconds,
            'vsync_start_us': frame.timestampInMicroseconds(
              ui.FramePhase.vsyncStart,
            ),
          },
      ];
      expect(frames, isNotEmpty);
      final error = tester.takeException();
      if (error != null) throw TestFailure('$name: $error');
      binding.reportData ??= <String, dynamic>{};
      binding.reportData!['actions'] = actions;
      binding.reportData!['raw_frames'] = rawFrames;
    }

    await measured('daily_list_scroll_500', () async {
      for (var i = 0; i < 30; i++) {
        await timed('daily_list_scroll', () async {
          await tester.fling(
            find.byType(ListView).first,
            Offset(0, i < 15 ? -550 : 550),
            1200,
          );
          await tester.pump(const Duration(milliseconds: 450));
        });
      }
    });
    await home();
    await measured('home_navigation_30_rounds', () async {
      for (var i = 0; i < 30; i++) {
        await timed('open_daily_list', day);
        await timed('return_home', home);
      }
    });
    await timed('company_calendar_route', () async {
      router.go(AppRoutes.company);
      await tester.pump(const Duration(seconds: 3));
      await until(
        () =>
            find.byType(TaskCalendarPage).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty,
        'company calendar data',
      );
      expect(find.text('加载失败'), findsNothing);
    });
    await measured('company_calendar_scroll', () async {
      final candidates = find.byType(Scrollable);
      expect(candidates, findsWidgets);
      for (var i = 0; i < 20; i++) {
        await tester.fling(
          candidates.first,
          Offset(0, i < 10 ? -420 : 420),
          1000,
        );
        await tester.pump(const Duration(milliseconds: 450));
      }
    });
    await home();
    await notify('finished');
    binding.reportData!['device'] = {
      'profile_mode': kProfileMode,
      'display_refresh_rate_hz':
          ui.PlatformDispatcher.instance.views.first.display.refreshRate,
      'physical_width':
          ui.PlatformDispatcher.instance.views.first.physicalSize.width,
      'physical_height':
          ui.PlatformDispatcher.instance.views.first.physicalSize.height,
      'device_pixel_ratio':
          ui.PlatformDispatcher.instance.views.first.devicePixelRatio,
      'business_date': today.iso,
    };
    binding.reportData!['actions'] = actions;
    binding.reportData!['raw_frames'] = rawFrames;
  });
}
