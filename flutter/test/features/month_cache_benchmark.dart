import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/company/company_date.dart';
import 'package:pandora_employee/features/daily_items/presentation/daily_items_providers.dart';

import '../support/month_items_fixture.dart';
import '../support/test_harness.dart';

void main() {
  test('month cache benchmark', () async {
    const count = int.fromEnvironment('ITEM_COUNT', defaultValue: 1000);
    const month = CompanyDate(2026, 12, 1);
    final fixture = monthItemsFixture(count);
    for (var run = 0; run <= 5; run++) {
      final container = buildTestContainer(
        backend: fixture.backend,
        user: employeeUser(),
      );
      try {
        final controller = container.read(dailyItemsProvider.notifier);
        fixture.offsets.clear();
        final before = ProcessInfo.currentRss;
        final watch = Stopwatch()..start();
        await controller.ensureMonths([month]);
        final layout = controller.monthLayout(month);
        watch.stop();
        final cold = watch.elapsedMicroseconds;
        final after = ProcessInfo.currentRss;
        expect(container.read(dailyItemsProvider).items.length, count);
        final pages = fixture.offsets.length;
        expect(pages, (count / 50).ceil());
        watch.reset();
        watch.start();
        for (var i = 0; i < 30; i++) {
          final day = month.addDays(i);
          await controller.ensureMonths([day]);
          if (!identical(layout, controller.monthLayout(day)))
            fail('cache miss');
        }
        watch.stop();
        final extra = fixture.offsets.length - pages;
        expect(extra, 0);
        if (run > 0) {
          // ignore: avoid_print
          print(
            'SAMPLE,$count,$run,$pages,$cold,$extra,${watch.elapsedMicroseconds},$before,$after',
          );
        }
      } finally {
        container.dispose();
        fixture.backend.requests.clear();
      }
    }
  });
}
