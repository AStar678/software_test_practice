// Frozen pre-optimization calculator for differential regression only.
import 'package:pandora_employee/core/company/company_date.dart';
import 'package:pandora_employee/features/daily_items/domain/daily_item.dart';
import 'package:pandora_employee/features/daily_items/domain/month_layout.dart';

class ReferenceMonthLayoutCalculator {
  const ReferenceMonthLayoutCalculator._();

  static MonthLayout compute({
    required CompanyDate month,
    required Iterable<DailyItem> items,
    int maxLanes = MonthLayout.maxLanes,
    bool fixedWeeks = true,
    Set<String> leadingIds = const {},
  }) {
    final monthStart = month.firstDayOfMonth;
    final monthEnd = month.lastDayOfMonth;
    final gridStart = CompanyCalendarGrid.gridStart(monthStart);
    final weekCount = fixedWeeks
        ? MonthLayout.fixedWeekCount
        : monthEnd.mondayOfWeek.differenceInDays(gridStart) ~/ 7 + 1;
    return MonthLayout(
      month: monthStart,
      weeks: _computeWeeks(
        monthStart,
        monthEnd,
        gridStart,
        weekCount,
        items,
        maxLanes,
        leadingIds,
      ),
    );
  }

  static WeekLayout computeFullWeek({
    required CompanyDate weekStart,
    required Iterable<DailyItem> items,
    required int maxLanes,
    Set<String> leadingIds = const {},
  }) => _computeWeeks(
    weekStart,
    weekStart.addDays(6),
    weekStart,
    1,
    items,
    maxLanes,
    leadingIds,
  ).single;

  static List<WeekLayout> _computeWeeks(
    CompanyDate monthStart,
    CompanyDate monthEnd,
    CompanyDate gridStart,
    int weekCount,
    Iterable<DailyItem> items,
    int maxLanes,
    Set<String> leadingIds,
  ) {
    final itemList = items.toList();

    final coveredByDay = <CompanyDate, List<DailyItem>>{};
    for (final item in itemList) {
      final from = item.startDate.isBefore(monthStart)
          ? monthStart
          : item.startDate;
      final to = item.endDate.isAfter(monthEnd) ? monthEnd : item.endDate;
      if (to.isBefore(from)) continue;
      for (var day = from; !day.isAfter(to); day = day.addDays(1)) {
        coveredByDay.putIfAbsent(day, () => <DailyItem>[]).add(item);
      }
    }

    final weeks = <WeekLayout>[];
    for (var weekIndex = 0; weekIndex < weekCount; weekIndex++) {
      final weekStart = gridStart.addDays(weekIndex * 7);
      final lanes = List<List<bool>>.generate(
        maxLanes,
        (_) => List<bool>.filled(7, false),
      );
      final bars = <BarLayout>[];
      final overflow = <CompanyDate, int>{};

      // 同一周内按起点、ID 排序，命中分配到首个可用车道。
      final weekItems =
          itemList.where((item) {
            final from = _maxDate(
              item.startDate,
              _maxDate(monthStart, weekStart),
            );
            final to = _minDate(
              item.endDate,
              _minDate(monthEnd, weekStart.addDays(6)),
            );
            return !to.isBefore(from);
          }).toList()..sort((a, b) {
            final aLeading = leadingIds.contains(a.id);
            final bLeading = leadingIds.contains(b.id);
            if (aLeading != bLeading) return aLeading ? -1 : 1;
            final startCompare = a.startDate.compareTo(b.startDate);
            return startCompare != 0 ? startCompare : a.id.compareTo(b.id);
          });

      for (final item in weekItems) {
        final segmentStart = _maxDate(
          item.startDate,
          _maxDate(monthStart, weekStart),
        );
        final segmentEnd = _minDate(
          item.endDate,
          _minDate(monthEnd, weekStart.addDays(6)),
        );
        final startColumn = segmentStart.differenceInDays(weekStart);
        final endColumn = segmentEnd.differenceInDays(weekStart);
        var lane = -1;
        for (var candidate = 0; candidate < maxLanes; candidate++) {
          var free = true;
          for (var column = startColumn; column <= endColumn; column++) {
            if (lanes[candidate][column]) {
              free = false;
              break;
            }
          }
          if (free) {
            lane = candidate;
            for (var column = startColumn; column <= endColumn; column++) {
              lanes[candidate][column] = true;
            }
            break;
          }
        }
        if (lane == -1) {
          for (
            var day = segmentStart;
            !day.isAfter(segmentEnd);
            day = day.addDays(1)
          ) {
            overflow[day] = (overflow[day] ?? 0) + 1;
          }
          continue;
        }
        bars.add(
          BarLayout(
            itemId: item.id,
            name: item.body,
            state: visualStateOf(item),
            startColumn: startColumn,
            endColumn: endColumn,
            lane: lane,
            continuesBefore: segmentStart.isAfter(item.startDate),
            continuesAfter: segmentEnd.isBefore(item.endDate),
            startDate: segmentStart,
            endDate: segmentEnd,
          ),
        );
      }

      final days = <DayCellLayout>[];
      for (var column = 0; column < 7; column++) {
        final date = weekStart.addDays(column);
        final inMonth = !date.isBefore(monthStart) && !date.isAfter(monthEnd);
        final covered = inMonth
            ? (coveredByDay[date] ?? const <DailyItem>[])
            : const <DailyItem>[];
        days.add(
          DayCellLayout(
            date: date,
            inMonth: inMonth,
            coveredItemIds: [for (final item in covered) item.id],
            overflowCount: overflow[date] ?? 0,
            openCount: covered.where((item) => !item.isCompleted).length,
            completedCount: covered.where((item) => item.isCompleted).length,
          ),
        );
      }
      weeks.add(WeekLayout(weekStart: weekStart, days: days, bars: bars));
    }

    return weeks;
  }

  static CompanyDate _maxDate(CompanyDate a, CompanyDate b) =>
      a.isAfter(b) ? a : b;

  static CompanyDate _minDate(CompanyDate a, CompanyDate b) =>
      a.isBefore(b) ? a : b;
}
