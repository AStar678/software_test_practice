// Run via backend/scripts/check_calendar_sessions.py. Flutter widget tests intercept
// HttpClient, so the transport below forwards each request to the local JAR via curl.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pandora_employee/features/approvals/presentation/approvals_pages.dart';
import 'package:pandora_employee/features/schedule/presentation/task_calendar_page.dart';
import 'package:pandora_employee/features/shell/entry_badges.dart';
import 'package:pandora_employee/features/tasks/presentation/task_detail_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/calendar_day_entrance_test.dart' show routerApp;
import '../support/test_harness.dart';

void main() {
  testWidgets(
    '双会话批准后红点消失，日历重进恢复有效操作',
    (tester) async {
      final dir = Platform.environment['CALENDAR_FIXTURE']!;
      final data = jsonDecode(
        File('$dir/demo-manifest.json').readAsStringSync(),
      );
      final day = data['businessDate'] as String;
      final old = Platform.environment['OLD_TITLE']!;
      final task = data['objects']['task-product-head-1-1']['id'];
      ProviderContainer scope(String role) {
        final server = FakeBackend();
        FakeResponse forward(FakeRequest request) {
          final url = Uri.http(
            '127.0.0.1:8080',
            '/api/v1${request.path}',
            request.query.map((k, v) => MapEntry(k, '$v')),
          );
          final result = Process.runSync('curl', [
            '-q',
            '-sS',
            '--max-time',
            '10',
            '-H',
            '@$dir/$role',
            '-X',
            request.method,
            '-H',
            'Content-Type: application/json',
            for (final key in ['If-Match', 'Idempotency-Key'])
              if (request.headers[key] != null) ...[
                '-H',
                '$key: ${request.headers[key]}',
              ],
            if (request.body != null) ...['-d', jsonEncode(request.body)],
            '-w',
            r'\n%{http_code}\n%header{etag}',
            url.toString(),
          ]);
          final lines = (result.stdout as String).split('\n');
          final etag = lines.removeLast();
          final status = int.parse(lines.removeLast());
          return FakeResponse(
            jsonDecode(lines.join()),
            status: status,
            etag: etag,
          );
        }

        for (final verb in ['GET', 'PATCH']) {
          server.onPattern(verb, RegExp('^/'), forward);
        }
        final container = buildTestContainer(
          backend: server,
          now: DateTime.parse('${day}T04:00:00Z'),
          user: employeeUser(
            id: data['identities'][role]['id'],
            role: role == 'middle' ? 'department_head' : 'team_head',
          ),
        );
        addTearDown(container.dispose);
        return container;
      }

      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1000, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final applicant = scope('product-head-1');
      final reviewer = scope('middle');
      final router = GoRouter(
        initialLocation: '/schedule',
        routes: [
          GoRoute(
            path: '/schedule',
            builder: (_, state) => const TaskCalendarPage(),
          ),
          GoRoute(
            path: '/tasks/:id',
            builder: (_, state) =>
                TaskDetailPage(taskId: state.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              Expanded(child: routerApp(applicant, router)),
              Expanded(
                child: wrapWithScope(
                  reviewer,
                  Scaffold(
                    body: Column(
                      children: [
                        const EntryBadge(
                          Icons.assignment_outlined,
                          reviews: true,
                        ),
                        Expanded(
                          child: ApprovalDetailPage(
                            requestId: Platform.environment['REVIEW_ID']!,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.descendant(
        of: find.byType(EntryBadge).last,
        matching: find.byType(Badge),
      );
      expect(tester.widget<Badge>(badge).isLabelVisible, isTrue);
      await tester.tap(
        find.byKey(ValueKey('task-bar-$task')).hitTestable().first,
      );
      await tester.pumpAndSettle();
      Future<void> open() async {
        final row = find
            .descendant(
              of: find.byType(TaskCalendarPage),
              matching: namePreview(old),
            )
            .first;
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text('查看当前申请'), findsOneWidget);
      expect(find.text('编辑任务'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('批准'));
      await tester.tap(find.text('批准'));
      await tester.pumpAndSettle();
      expect(tester.widget<Badge>(badge).isLabelVisible, isFalse);
      await open();
      expect(find.text('查看当前申请'), findsNothing);
      expect(find.text('编辑任务'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TaskDetailPage),
          matching: find.text('原画风格最终校准'),
        ),
        findsOneWidget,
      );
    },
    skip: Platform.environment['CALENDAR_FIXTURE'] == null,
  );
}
