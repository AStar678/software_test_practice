import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/providers.dart';
import 'package:pandora_employee/features/shell/entry_badges.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets('红点分页、恢复前台、失败保留、已读与审核互不影响，换号丢弃迟到响应', (tester) async {
    var epoch = 1;
    var unread = 1;
    var pending = true;
    var offline = false;
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/notifications',
      (_) => FakeResponse({
        'items': [],
        'unreadCount': unread,
      }, status: offline ? 503 : 200),
    );
    backend.on('GET', '/approval-requests', (request) {
      final first = request.query['offset'] == 0;
      return FakeResponse({
        'items': [
          {'status': !first && pending ? 'pending' : 'approved'},
        ],
        'total': 2,
        if (first) 'nextCursor': '1',
      });
    });
    final scope = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => epoch,
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      wrapWithScope(
        scope,
        const Row(
          children: [
            EntryBadge(Icons.notifications_none),
            EntryBadge(Icons.assignment_outlined, reviews: true),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    List<bool> dots() => tester
        .widgetList<Badge>(find.byType(Badge))
        .map((b) => b.isLabelVisible)
        .toList();
    expect(dots(), [true, true]);
    expect(backend.requestsFor('GET', '/approval-requests'), hasLength(2));
    expect(
      backend
          .requestsFor('GET', '/approval-requests')
          .map((r) => r.query['mine']),
      everyElement('reviewer'),
    );
    unread = 0;
    offline = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(dots(), [true, true]);
    offline = false;
    unawaited(scope.read(unreadBadge.notifier).refresh(afterWrite: true));
    await tester.pumpAndSettle();
    expect(dots(), [false, true]);
    pending = false;
    unawaited(scope.read(reviewBadge.notifier).refresh(afterWrite: true));
    await tester.pumpAndSettle();
    expect(dots(), [false, false]);
    final old = Completer<FakeResponse>();
    backend.on('GET', '/approval-requests', (_) => old.future);
    unawaited(scope.read(reviewBadge.notifier).refresh());
    await tester.pump();
    backend.on(
      'GET',
      '/approval-requests',
      (_) => FakeResponse({'pendingCount': 0, 'items': []}),
    );
    epoch++;
    scope.invalidate(accountEpochProvider);
    await tester.pumpAndSettle();
    old.complete(FakeResponse({'pendingCount': 1, 'items': []}));
    await tester.pumpAndSettle();
    expect(dots(), [false, false]);
  });
}
