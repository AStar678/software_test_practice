import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/company/company_date.dart';
import 'package:pandora_employee/core/providers.dart';
import 'package:pandora_employee/features/daily_items/domain/daily_item.dart';
import 'package:pandora_employee/features/daily_items/domain/month_layout.dart';
import 'package:pandora_employee/features/daily_items/presentation/daily_items_providers.dart';

import '../support/month_items_fixture.dart';
import '../support/month_layout_reference.dart';
import '../support/test_harness.dart';

Map<String, Object?> projection(MonthLayout layout) => {
  'month': layout.month.iso,
  'weeks': [
    for (final week in layout.weeks)
      {
        'start': week.weekStart.iso,
        'days': [
          for (final day in week.days)
            [
              day.date.iso,
              day.inMonth,
              day.coveredItemIds,
              day.overflowCount,
              day.openCount,
              day.completedCount,
            ],
        ],
        'bars': [
          for (final bar in week.bars)
            [
              bar.itemId,
              bar.name,
              bar.state.name,
              bar.startColumn,
              bar.endColumn,
              bar.lane,
              bar.continuesBefore,
              bar.continuesAfter,
              bar.startDate.iso,
              bar.endDate.iso,
            ],
        ],
      },
  ],
};

void main() {
  test('单月 1001 条事项分批拉取，反复进入复用缓存，刷新后移除末页删除项', () async {
    const month = CompanyDate(2026, 12, 1);
    final (:backend, :offsets, :rows) = monthItemsFixture(1001);
    final container = buildTestContainer(backend: backend, user: employeeUser());
    addTearDown(container.dispose);
    final controller = container.read(dailyItemsProvider.notifier);
    await controller.ensureMonths([month]);
    expect(container.read(dailyItemsProvider).items.length, 1001);
    expect(offsets, List.generate(21, (i) => i * 50));
    final layout = controller.monthLayout(month);
    offsets.clear();
    for (var i = 0; i < 30; i++) {
      final date = month.addDays(i);
      await controller.ensureMonths([date]);
      expect(controller.monthLayout(date), same(layout));
    }
    expect(offsets, isEmpty);

    rows.removeLast();
    await controller.retryMonth(month);
    expect(offsets, List.generate(20, (i) => i * 50));
    final state = container.read(dailyItemsProvider);
    expect(state.windowFor(month)?.complete, isTrue);
    expect(state.items.length, 1000);
    expect(state.byId('item-1000'), isNull);
    expect(controller.monthLayout(month), isNot(same(layout)));
  });

  test('optimized layout preserves full hit lists, lanes, status and overflow against the prior algorithm', () {
    final random = Random(132026);
    for (var sample = 0; sample < 80; sample++) {
      final month = sample.isEven
          ? const CompanyDate(2024, 2, 1)
          : const CompanyDate(2026, 12, 1);
      final items = List.generate(70, (i) {
        final start = month.addDays(random.nextInt(120) - 60);
        return DailyItem(
          id: 'item-$i',
          body: 'Body $i',
          startDate: start,
          endDate: start.addDays(i % 11 == 0 ? -1 : random.nextInt(70)),
          completed: i % 4 == 0,
          status: i % 3 == 0 ? 'overdue' : 'open',
          rowVersion: 1,
        );
      });
      items.shuffle(random);
      final lanes = sample % 8;
      final leading = {for (final item in items.take(5)) item.id};
      final actual = MonthLayoutCalculator.compute(
        month: month,
        items: items,
        maxLanes: lanes,
        fixedWeeks: sample % 3 == 0,
        leadingIds: leading,
      );
      final expected = ReferenceMonthLayoutCalculator.compute(
        month: month,
        items: items,
        maxLanes: lanes,
        fixedWeeks: sample % 3 == 0,
        leadingIds: leading,
      );
      expect(
        projection(actual),
        projection(expected),
        reason: 'sample $sample',
      );
      final week = month.addDays(sample % 25).mondayOfWeek;
      final a = MonthLayoutCalculator.computeFullWeek(
        weekStart: week,
        items: items,
        maxLanes: lanes,
        leadingIds: leading,
      );
      final b = ReferenceMonthLayoutCalculator.computeFullWeek(
        weekStart: week,
        items: items,
        maxLanes: lanes,
        leadingIds: leading,
      );
      expect(
        projection(MonthLayout(month: week, weeks: [a])),
        projection(MonthLayout(month: week, weeks: [b])),
      );
    }
  });

  test('layout cache is reused, refreshed after changes/deletion and cleared on account epoch changes', () async {
    var epoch = 1;
    var rows = <Map<String, Object?>>[
      {
        'id': 'one',
        'body': 'Before',
        'startDate': '2026-11-10',
        'endDate': '2026-11-12',
        'completed': false,
        'status': 'open',
        'rowVersion': 1,
      },
    ];
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/daily-items',
      (request) => FakeResponse({
        'items': rows,
        'total': rows.length,
        'nextOffset': null,
      }),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => epoch,
    );
    addTearDown(container.dispose);
    final controller = container.read(dailyItemsProvider.notifier);
    const month = CompanyDate(2026, 11, 1);
    await controller.ensureMonths([month]);
    final first = controller.monthLayout(month);
    expect(
      identical(first, controller.monthLayout(const CompanyDate(2026, 11, 20))),
      isTrue,
    );
    rows = [
      {
        ...rows.single,
        'body': 'Changed',
        'completed': true,
        'status': 'completed',
        'rowVersion': 2,
      },
    ];
    await controller.retryMonth(month);
    final changed = controller.monthLayout(month);
    expect(identical(first, changed), isFalse);
    expect(changed.weeks.expand((w) => w.bars).first.name, 'Changed');
    expect(
      changed.weeks.expand((w) => w.bars).first.state,
      DailyItemVisualState.completed,
    );
    rows = [];
    await controller.retryMonth(month);
    expect(controller.monthLayout(month).isEmpty, isTrue);
    rows = [
      {
        'id': 'old-account',
        'body': 'Private old account',
        'startDate': '2026-11-10',
        'endDate': '2026-11-12',
        'completed': false,
        'status': 'open',
        'rowVersion': 1,
      },
    ];
    await controller.retryMonth(month);
    expect(controller.monthLayout(month).isEmpty, isFalse);
    epoch++;
    container.invalidate(accountEpochProvider);
    expect(container.read(dailyItemsProvider).items, isEmpty);
    expect(
      container.read(dailyItemsProvider.notifier).monthLayout(month).isEmpty,
      isTrue,
    );
  });

  test(
    'layout cache evicts old months instead of retaining every browsed layout',
    () {
      final container = buildTestContainer(
        backend: FakeBackend(),
        user: employeeUser(),
      );
      addTearDown(container.dispose);
      final controller = container.read(dailyItemsProvider.notifier);
      const month = CompanyDate(2026, 1, 1);
      final first = controller.monthLayout(month);
      for (var i = 1; i <= 12; i++) {
        controller.monthLayout(month.addMonths(i));
      }
      expect(identical(controller.monthLayout(month), first), isFalse);
    },
  );
}
