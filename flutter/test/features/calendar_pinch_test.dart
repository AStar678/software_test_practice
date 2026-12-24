import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/preferences/app_preferences.dart';
import 'package:pandora_employee/core/router/read_context.dart';
import 'package:pandora_employee/features/schedule/presentation/task_calendar_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_harness.dart';

Map<String, Object?> denseTask(int index) => {
  'id': 'dense$index',
  'taskId': 'dense$index',
  'title': '密集任务$index',
  'description': '',
  'priority': 'medium',
  'allDay': true,
  'startDate': '2026-11-30',
  'dueDate': '2026-12-02',
  'executionState': 'todo',
  'status': 'applied',
  'assigneeIds': ['u1'],
  'rowVersion': 1,
  'published': true,
  'pending': false,
  'frozen': false,
  'canReschedule': true,
  'canPin': true,
  'canTablePin': true,
  'pinned': false,
  'editableFields': ['startDate', 'dueDate'],
  'participants': [
    {'id': 'u1', 'displayName': '亚里士多德'},
  ],
};

FakeBackend denseBackend() {
  final backend = FakeBackend();
  backend.on(
    'GET',
    '/tasks',
    (_) => FakeResponse({
      'items': [for (var index = 0; index < 5; index++) denseTask(index)],
      'nextCursor': null,
    }),
  );
  return backend;
}

/// 2026-11-30 是周一：起始偏移 380 让十一月最后一周落在视口中间，
/// 十二月月块（含月标题与首周）仍在下方可见，便于覆盖跨月锚点。
Future<void> pumpDense(
  WidgetTester tester, {
  String? personId,
  FakeBackend? backend,
  String lastDate = '2026-11-30',
  String lastOffset = '380',
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = await AppPreferences.load('u1', calendarPerson: personId);
  await prefs.setString('calendar.lastDate', lastDate);
  await prefs.setString('calendar.lastOffset', lastOffset);
  final container = buildTestContainer(
    backend: backend ?? denseBackend(),
    user: employeeUser(),
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    wrapWithScope(
      container,
      personId == null
          ? const TaskCalendarPage()
          : TaskCalendarPage(
              assigneeId: personId,
              personName: '下属',
              readContext: SubordinateReadContext(
                personId: personId,
                personName: '下属',
                chainOrigin: '/people',
              ),
            ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder monthList() => find.byType(ListView).first;

/// 每个日期只在所属月份渲染一次。
Finder dayHeader(String iso) =>
    find.byKey(ValueKey('task-date-header-$iso'));

Rect headerRect(WidgetTester tester, String iso) =>
    tester.getRect(dayHeader(iso));

ScrollableState monthScroll(WidgetTester tester) => tester.state<ScrollableState>(
  find.descendant(of: monthList(), matching: find.byType(Scrollable)).first,
);

/// 日头装饰盒在日单元格内有 1 逻辑像素上边距，据此从日头矩形还原周行顶。
double weekRowTopOf(WidgetTester tester, String iso) =>
    headerRect(tester, iso).top - 1;

/// 同一月块内相邻两周的日头顶差就是周行高（含周内任务轨道容量）。
double weekRowHeightAround(
  WidgetTester tester,
  String previousIso,
  String iso,
) =>
    headerRect(tester, iso).top -
    headerRect(tester, previousIso).top;

class PinchFingers {
  PinchFingers(this.first, this.second);

  final TestGesture first;
  final TestGesture second;
}

Future<PinchFingers> startPinch(
  WidgetTester tester,
  Offset center, {
  double gap = 80,
}) async {
  final first = await tester.startGesture(center - Offset(0, gap / 2));
  final second = await tester.startGesture(center + Offset(0, gap / 2));
  await tester.pump(const Duration(milliseconds: 16));
  return PinchFingers(first, second);
}

/// 手势几何在下一帧布局后折算为滚动补偿，因此需要两帧才能观测稳定坐标。
Future<void> settlePinch(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}

Future<void> movePinch(
  WidgetTester tester,
  PinchFingers fingers,
  Offset firstDelta,
  Offset secondDelta,
) async {
  await fingers.first.moveBy(firstDelta);
  await fingers.second.moveBy(secondDelta);
  await settlePinch(tester);
}

Future<void> endPinch(
  WidgetTester tester,
  PinchFingers fingers, {
  bool cancel = false,
}) async {
  if (cancel) {
    await fingers.first.cancel();
    await fingers.second.cancel();
  } else {
    await fingers.first.up();
    await fingers.second.up();
  }
  await settlePinch(tester);
}

Future<void> pinch(
  WidgetTester tester,
  Offset center, {
  required double startGap,
  required double endGap,
  bool cancel = false,
}) async {
  final fingers = await startPinch(tester, center, gap: startGap);
  final delta = (endGap - startGap) / 2;
  await movePinch(tester, fingers, Offset(0, -delta), Offset(0, delta));
  await endPinch(tester, fingers, cancel: cancel);
}

/// 断言手势开始时落在中心下的周内位置在缩放后仍位于最新中心下。
void expectWeekPointUnderCenter(
  WidgetTester tester, {
  required String previousWeekIso,
  required String weekIso,
  required double fraction,
  required Offset center,
  double tolerance = 2.5,
  String? reason,
}) {
  final rowTop = weekRowTopOf(tester, weekIso);
  final rowHeight = weekRowHeightAround(
    tester,
    previousWeekIso,
    weekIso,
  );
  expect(
    rowTop + fraction * rowHeight,
    closeTo(center.dy, tolerance),
    reason: reason,
  );
}

void main() {
  for (final person in <String?>[null, 'p1']) {
    testWidgets('月外留白不产生第二个焦点或点击入口 $person', (tester) async {
      await pumpDense(tester, personId: person);
      expect(dayHeader('2026-11-30'), findsOneWidget);
      final first = headerRect(tester, '2026-12-01').center;
      final second = headerRect(tester, '2026-12-02').center;
      final blank = first - (second - first);
      expect(blank.dx, greaterThan(0));
      expect(blank.dy, lessThan(900));
      await tester.tapAt(blank);
      await tester.pumpAndSettle();
      expect(find.byTooltip('返回月历'), findsNothing);
      expect(find.byKey(const ValueKey('task-date-header-2026-12-01')), findsOneWidget);
    });
  }

  testWidgets('固定中心：周内位置跟随中心，周高与容量变化，释放无额外位移', (tester) async {
    await pumpDense(tester);
    expect(find.text('+2'), findsWidgets, reason: '紧凑周高只放三轨，其余显示 +N');
    final center = Offset(195, headerRect(tester, '2026-11-30').top);
    final contentBefore = headerRect(tester, '2026-11-30').top - center.dy;
    final rowBefore = weekRowHeightAround(tester, '2026-11-23', '2026-11-30');
    final offsetBefore = monthScroll(tester).position.pixels;
    expect(offsetBefore, greaterThan(0), reason: '起始锚点在 11 月 30 日附近');
    final titleBefore = tester.getRect(find.text('2026年11月'));
    final headerBefore = headerRect(tester, '2026-11-30');

    final fingers = await startPinch(tester, center);
    await movePinch(tester, fingers, const Offset(0, -80), const Offset(0, 80));

    final rowDuring = weekRowHeightAround(tester, '2026-11-23', '2026-11-30');
    expect(
      (rowDuring - rowBefore).abs(),
      greaterThan(40),
      reason: '周高实际变化，可见容量随之变化',
    );
    final contentDuring = headerRect(tester, '2026-11-30').top - center.dy;
    expect(
      contentDuring,
      closeTo(contentBefore, 3),
      reason: '固定中心下同一周内位置保持不动',
    );
    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(center.dy, 3),
      reason: '手势中中心下的日头仍在中心',
    );

    final lastInGesture = headerRect(tester, '2026-11-30');
    await endPinch(tester, fingers);
    final released = headerRect(tester, '2026-11-30');
    expect(
      released.top,
      closeTo(lastInGesture.top, 1),
      reason: '释放不跳回视口顶部日期',
    );
    expect(
      monthScroll(tester).position.pixels,
      isNot(closeTo(0, .5)),
      reason: '释放后不以顶部日期作锚点',
    );

    expect(find.text('+2'), findsNothing, reason: '拉开后轨道容纳全部任务');
    for (var index = 0; index < 5; index++) {
      expect(
        find.byKey(ValueKey('task-bar-dense$index')),
        findsWidgets,
        reason: '第 $index 条不再隐藏',
      );
    }
    expect(find.text('2026年11月'), findsOneWidget, reason: '拉开后仍在原月份');
    final titleAfter = tester.getRect(find.text('2026年11月'));
    expect(titleAfter.size, titleBefore.size, reason: '月标题文字不被缩放');
    expect(titleAfter.left, titleBefore.left, reason: '月标题横向位置不变');
    final headerAfter = headerRect(tester, '2026-11-30');
    expect(headerAfter.left, headerBefore.left, reason: '横向网格与列位置不变');
    expect(headerAfter.width, headerBefore.width, reason: '横向网格宽度不变');
    expect(find.textContaining('完整清单'), findsNothing, reason: '密度变化不打开清单');
    expect(find.text('确认调整排期'), findsNothing, reason: '密度变化不触发排期');
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动中心：内容跟随最新中心且周高保持不变', (tester) async {
    await pumpDense(tester);
    final startCenter = Offset(195, headerRect(tester, '2026-11-30').top);
    final rowBefore = weekRowHeightAround(tester, '2026-11-23', '2026-11-30');
    final offsetBefore = monthScroll(tester).position.pixels;
    final fingers = await startPinch(tester, startCenter);

    // 两指同向下移，间距不变：周高不变，内容必须跟随最新中心。
    await movePinch(tester, fingers, const Offset(0, 60), const Offset(0, 60));
    final downCenter = startCenter + const Offset(0, 60);
    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(downCenter.dy, 3),
      reason: '中心下移后同一周内位置仍在新中心下',
    );
    expect(
      weekRowHeightAround(tester, '2026-11-23', '2026-11-30'),
      closeTo(rowBefore, .5),
      reason: '间距不变时周高不变',
    );
    expect(
      monthScroll(tester).position.pixels,
      closeTo(offsetBefore - 60, 2),
      reason: '为维持中心内容而反向滚动',
    );

    // 两指同向上移，中心越过起始位置。
    await movePinch(tester, fingers, const Offset(0, -130), const Offset(0, -130));
    final upCenter = startCenter + const Offset(0, -70);
    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(upCenter.dy, 3),
      reason: '中心上移后内容继续跟随',
    );
    expect(
      weekRowHeightAround(tester, '2026-11-23', '2026-11-30'),
      closeTo(rowBefore, .5),
    );

    final lastInGesture = headerRect(tester, '2026-11-30').top;
    await endPinch(tester, fingers);
    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(lastInGesture, 1),
      reason: '释放不产生额外位移',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('视口上部中心：靠近起始月份边界也保持最新中心内容', (tester) async {
    await pumpDense(tester);
    // 中心落在视口上部（十一月十六日周行），滚动窗口需要在手势中向前补月。
    final center = Offset(195, headerRect(tester, '2026-11-16').top);
    expect(center.dy, lessThan(300), reason: '中心位于视口上部');
    final fingers = await startPinch(tester, center);
    await movePinch(tester, fingers, const Offset(0, -60), const Offset(0, 60));
    expect(
      headerRect(tester, '2026-11-16').top,
      closeTo(center.dy, 3),
      reason: '上部中心下的同一周内位置保持',
    );
    final movedCenter = center + const Offset(0, 30);
    await movePinch(tester, fingers, const Offset(0, 30), const Offset(0, 30));
    expect(
      headerRect(tester, '2026-11-16').top,
      closeTo(movedCenter.dy, 3),
      reason: '中心移动后仍随最新中心',
    );
    final lastInGesture = headerRect(tester, '2026-11-16').top;
    await endPinch(tester, fingers);
    expect(
      headerRect(tester, '2026-11-16').top,
      closeTo(lastInGesture, 1),
      reason: '释放不跳回顶部日期',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('最后一次移动尚未补偿就释放仍按最终几何补偿且不跳位', (tester) async {
    await pumpDense(tester);
    final center = Offset(195, headerRect(tester, '2026-11-30').top);
    final rowBefore = weekRowHeightAround(tester, '2026-11-23', '2026-11-30');
    final fingers = await startPinch(tester, center);
    await movePinch(tester, fingers, const Offset(0, -40), const Offset(0, 40));
    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(center.dy, 3),
      reason: '补偿帧已应用',
    );

    // 再移动一次但不渲染补偿帧就抬手：最终几何必须被合并补偿且只补偿一次。
    await fingers.first.moveBy(const Offset(0, -30));
    await fingers.second.moveBy(const Offset(0, 30));
    await fingers.first.up();
    await fingers.second.up();
    await settlePinch(tester);

    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(center.dy, 3),
      reason: '释放前未落帧的最终几何仍保持中心内容，不额外跳位',
    );
    expect(
      weekRowHeightAround(tester, '2026-11-23', '2026-11-30'),
      greaterThan(rowBefore + 40),
      reason: '最终周高已生效',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('跨月边界：十一月最后一周在十二月块上方仍保持周内位置', (tester) async {
    await pumpDense(tester);
    expect(find.text('2026年12月'), findsOneWidget, reason: '相邻月块同时可见');
    expect(dayHeader('2026-11-30'), findsOneWidget);
    expect(dayHeader('2026-12-01'), findsOneWidget);
    final decFirstRowTop = weekRowTopOf(tester, '2026-12-01');
    expect(decFirstRowTop, greaterThan(0), reason: '十二月首周在视口内');
    expect(
      decFirstRowTop,
      greaterThan(weekRowTopOf(tester, '2026-11-30')),
      reason: '十一月最后一周在十二月月块之前',
    );

    // 中心落在十一月最后一周的周行中部（非日头处），锁定周内相对位置。
    final rowTop = weekRowTopOf(tester, '2026-11-30');
    final rowHeight = weekRowHeightAround(tester, '2026-11-23', '2026-11-30');
    final center = Offset(195, rowTop + rowHeight * .55);
    final fraction = (center.dy - rowTop) / rowHeight;
    final offsetBefore = monthScroll(tester).position.pixels;

    final fingers = await startPinch(tester, center);
    await movePinch(tester, fingers, const Offset(0, -70), const Offset(0, 70));
    expect(
      weekRowHeightAround(tester, '2026-11-23', '2026-11-30'),
      greaterThan(rowHeight + 30),
      reason: '跨月边界处同样改变周高',
    );
    expectWeekPointUnderCenter(
      tester,
      previousWeekIso: '2026-11-23',
      weekIso: '2026-11-30',
      fraction: fraction,
      center: center,
      reason: '十一月最后一周的周内位置仍跟随中心',
    );

    // 中心下移到十二月首周附近：同一手势内换到新中心，但仍锁定十一月该周。
    final movedCenter = center + const Offset(0, 40);
    await movePinch(tester, fingers, const Offset(0, 40), const Offset(0, 40));
    expect(
      weekRowTopOf(tester, '2026-11-30') - movedCenter.dy,
      lessThan(0),
      reason: '十一月最后一周仍在十二月块之前',
    );
    expectWeekPointUnderCenter(
      tester,
      previousWeekIso: '2026-11-23',
      weekIso: '2026-11-30',
      fraction: fraction,
      center: movedCenter,
      reason: '移动中心后同一周仍随最新中心',
    );

    final lastInGesture = headerRect(tester, '2026-11-30').top;
    await endPinch(tester, fingers, cancel: true);
    expect(
      headerRect(tester, '2026-11-30').top,
      closeTo(lastInGesture, 1),
      reason: '取消同样不产生额外位移',
    );
    expect(monthScroll(tester).position.pixels, isNot(offsetBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一纵差下横向分开不改变周高，纵差变化仍连续', (tester) async {
    await pumpDense(tester);
    final center = Offset(195, headerRect(tester, '2026-12-07').top);
    double rowNow() => weekRowHeightAround(
      tester,
      '2026-12-01',
      '2026-12-07',
    );
    final rowBefore = rowNow();

    // 起手两指纯竖直，纵向间距 80，中心固定。
    final fingers = await startPinch(tester, center, gap: 80);
    await movePinch(tester, fingers, const Offset(-30, 0), const Offset(30, 0));
    expect(
      rowNow(),
      closeTo(rowBefore, .5),
      reason: '纵差和中心不变时，横向分离不改变周高',
    );
    expect(headerRect(tester, '2026-12-07').top, closeTo(center.dy, 2));

    // 只改变纵向间距 80 → 120（同时横向分离）：周高按纵差比例连续变化。
    await movePinch(tester, fingers, const Offset(-40, -20), const Offset(40, 20));
    expect(
      rowNow(),
      closeTo(rowBefore + (86 * 120 / 80 - 86), 2),
      reason: '周高只按连续的纵向间距比例变化',
    );

    final lastInGesture = headerRect(tester, '2026-12-07').top;
    await endPinch(tester, fingers);
    expect(
      headerRect(tester, '2026-12-07').top,
      closeTo(lastInGesture, 1),
      reason: '释放不额外定位',
    );
    expect(tester.takeException(), isNull);
  });

  for (final startGap in [0.0, 0.5]) {
    testWidgets('纵差 $startGap 起手时横移不缩放，纵移连续缩放', (tester) async {
      await pumpDense(tester);
      final center = Offset(195, headerRect(tester, '2026-12-07').top);
      double rowHeight() => weekRowHeightAround(
        tester,
        '2026-12-01',
        '2026-12-07',
      );
      final initialHeight = rowHeight();
      final first = await tester.startGesture(
        center + Offset(-40, -startGap / 2),
      );
      final second = await tester.startGesture(
        center + Offset(40, startGap / 2),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final fingers = PinchFingers(first, second);

      await movePinch(tester, fingers, const Offset(-20, 0), const Offset(20, 0));
      expect(rowHeight(), closeTo(initialHeight, .5));

      await movePinch(tester, fingers, const Offset(0, -.5), const Offset(0, .5));
      expect(rowHeight() - initialHeight, allOf(greaterThan(.5), lessThan(5)));
      final firstHeight = rowHeight();

      await movePinch(
        tester,
        fingers,
        const Offset(-5, -.5),
        const Offset(5, .5),
      );
      expect(rowHeight() - firstHeight, closeTo(firstHeight - initialHeight, .5));
      expect(headerRect(tester, '2026-12-07').top, closeTo(center.dy, 2));

      await endPinch(tester, fingers);
      expect(headerRect(tester, '2026-12-07').top, closeTo(center.dy, 2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('斜向捏合跨过旧竖直阈值不突跳且内容跟随中心', (tester) async {
    await pumpDense(tester);
    final center = Offset(195, headerRect(tester, '2026-12-07').top);
    final rowBefore = weekRowHeightAround(tester, '2026-12-01', '2026-12-07',);
    expect(center.dy, lessThan(900), reason: '十二月七日周行在视口内');
    double rowNow() => weekRowHeightAround(
      tester,
      '2026-12-01',
      '2026-12-07',
    );
    // 周高以起手行高为基准随纵差线性变化：rowBefore + (86 × 比例 − 86)。
    double expectedHeight(double ratio) => rowBefore + (86 * ratio - 86);

    // 起手纵向间距 60、横向 20；随后横向和纵向同时改变。
    final first = await tester.startGesture(center + const Offset(-10, -30));
    final second = await tester.startGesture(center + const Offset(10, 30));
    await tester.pump(const Duration(milliseconds: 16));
    final fingers = PinchFingers(first, second);

    Future<void> expectTracked(String label) async {
      expect(
        headerRect(tester, '2026-12-07').top,
        closeTo(center.dy, 3),
        reason: '$label：内容点在中心下',
      );
    }

    await expectTracked('起始');
    await movePinch(tester, fingers, const Offset(-20, -20), const Offset(20, 20));
    await expectTracked('竖直间距 100、横向 60');
    expect(rowNow(), closeTo(expectedHeight(100 / 60), 2),
        reason: '斜向手势只按纵向间距折算周高');

    await movePinch(tester, fingers, const Offset(-30, 10), const Offset(30, -10));
    await expectTracked('竖直间距 80、横向 120');
    expect(rowNow(), closeTo(expectedHeight(80 / 60), 2),
        reason: '横向继续变大不改变周高');

    await movePinch(tester, fingers, const Offset(0, 35), const Offset(0, -35));
    await expectTracked('竖直间距 10（跨过旧 12 像素阈值）');
    expect(rowNow(), closeTo(rowBefore + (72 - 86), 1),
        reason: '低于最小周高时连续夹紧而不突跳');

    final lastInGesture = headerRect(tester, '2026-12-07').top;
    await endPinch(tester, fingers);
    expect(
      headerRect(tester, '2026-12-07').top,
      closeTo(lastInGesture, 1),
      reason: '斜向手势释放不跳位',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('整周没有当月日期时仍按该周行锚定（二月末尾空周）', (tester) async {
    await pumpDense(tester, lastDate: '2027-02-15', lastOffset: '150');
    // 2027 年 2 月从周一开始且只有 28 天：第 5、6 周整周都是三月日期，
    // 该月块内没有注册日格 key，仍必须按二月月块中的周行锚定。
    expect(find.text('2027年2月'), findsOneWidget);
    final rowHeight = weekRowHeightAround(tester, '2027-02-08', '2027-02-15');
    final febRowTop = weekRowTopOf(tester, '2027-02-15');
    final center = Offset(195, febRowTop + 2 * rowHeight + rowHeight * .5);
    double emptyRowPoint() {
      final height = weekRowHeightAround(tester, '2027-02-08', '2027-02-15');
      return weekRowTopOf(tester, '2027-02-15') + 2 * height + height * .5;
    }

    expect(emptyRowPoint(), closeTo(center.dy, .5));
    final fingers = await startPinch(tester, center);
    await movePinch(tester, fingers, const Offset(0, -60), const Offset(0, 60));
    expect(
      weekRowHeightAround(tester, '2027-02-08', '2027-02-15'),
      greaterThan(rowHeight + 30),
      reason: '二月月块周高实际变化',
    );
    expect(
      emptyRowPoint(),
      closeTo(center.dy, 3),
      reason: '没有当月日期的整周仍锁定在双指中心下，不退化为固定头部',
    );
    final lastInGesture = emptyRowPoint();
    await endPinch(tester, fingers);
    expect(emptyRowPoint(), closeTo(lastInGesture, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('双指中心落在月标题固定布局时锚定固定头部', (tester) async {
    await pumpDense(tester);
    expect(dayHeader('2026-11-30'), findsOneWidget);
    expect(dayHeader('2026-12-01'), findsOneWidget);
    final decFirstRowTop = weekRowTopOf(tester, '2026-12-01');
    // 中心落在十二月月标题/周标题区域，位于首周行之上。
    final center = Offset(195, decFirstRowTop - 14);
    expect(
      center.dy,
      lessThan(decFirstRowTop),
      reason: '中心位于十二月首周行之上',
    );
    final rowHeightBefore = weekRowHeightAround(
      tester,
      '2026-12-07',
      '2026-12-14',
    );
    final headerBefore = headerRect(tester, '2026-12-01').top;

    final fingers = await startPinch(tester, center);
    await movePinch(tester, fingers, const Offset(0, -70), const Offset(0, 70));

    final rowHeightDuring = weekRowHeightAround(
      tester,
      '2026-12-07',
      '2026-12-14',
    );
    expect(
      (rowHeightDuring - rowHeightBefore).abs(),
      greaterThan(30),
      reason: '周高实际变化',
    );
    expect(
      headerRect(tester, '2026-12-01').top,
      closeTo(headerBefore, 2),
      reason: '固定月标题/周标题不随周高缩放，首周行顶保持固定',
    );

    final lastInGesture = headerRect(tester, '2026-12-01').top;
    await endPinch(tester, fingers);
    expect(
      headerRect(tester, '2026-12-01').top,
      closeTo(lastInGesture, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('密集跨月夹具双指拉开增加容量并保持周内锚点，收拢恢复 +N', (tester) async {
    await pumpDense(tester);
    expect(find.text('+2'), findsWidgets, reason: '紧凑周高只放三轨，其余显示 +N');
    expect(find.byKey(const ValueKey('task-bar-dense4')), findsNothing);
    final scroll = monthScroll(tester);
    final offsetBefore = scroll.position.pixels;
    expect(offsetBefore, greaterThan(0), reason: '起始锚点在 11 月 30 日附近');

    final center = tester.getCenter(monthList());
    final rowTop = weekRowTopOf(tester, '2026-11-30');
    final rowHeight = weekRowHeightAround(tester, '2026-11-23', '2026-11-30');
    final fraction = ((center.dy - rowTop) / rowHeight).clamp(0.0, 1.0);

    final fingers = await startPinch(tester, center, gap: 80);
    await movePinch(tester, fingers, const Offset(0, -90), const Offset(0, 90));
    expectWeekPointUnderCenter(
      tester,
      previousWeekIso: '2026-11-23',
      weekIso: '2026-11-30',
      fraction: fraction,
      center: center,
      reason: '双指中心下的周内位置不变',
    );
    await endPinch(tester, fingers);

    expect(find.text('+2'), findsNothing, reason: '拉开后轨道容纳全部任务');
    for (var index = 0; index < 5; index++) {
      expect(
        find.byKey(ValueKey('task-bar-dense$index')),
        findsWidgets,
        reason: '第 $index 条不再隐藏',
      );
    }
    final anchorAfter = tester.getRect(
      find.byKey(const ValueKey('task-bar-dense0')).first,
    );
    expect(anchorAfter.top, greaterThanOrEqualTo(0));
    expect(anchorAfter.bottom, lessThanOrEqualTo(900));
    expect(find.text('2026年11月'), findsOneWidget, reason: '拉开后仍在原月份');
    expect(
      monthScroll(tester).position.pixels,
      greaterThan(0),
      reason: '以同一周内位置维持滚动锚点，不跳回月首',
    );

    final prefs = await AppPreferences.load('u1');
    expect(prefs.getString('calendar.weekHeight'), isNotNull);

    await pinch(tester, center, startGap: 260, endGap: 80);
    expect(find.textContaining('+'), findsWidgets, reason: '收拢后按新容量重新计算 +N');
    expect(tester.takeException(), isNull);
  });

  testWidgets('双指后单指滚动、短按和取消都可用且不发出写请求', (tester) async {
    final backend = denseBackend();
    await pumpDense(tester, backend: backend);
    final scroll = monthScroll(tester);
    final center = tester.getCenter(monthList());
    final offset = scroll.position.pixels;

    await pinch(tester, center, startGap: 80, endGap: 240, cancel: true);
    expect(
      find.textContaining('完整清单'),
      findsNothing,
      reason: '双指取消不打开清单',
    );
    await tester.drag(monthList(), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(
      scroll.position.pixels,
      isNot(offset),
      reason: '双指取消后单指滚动恢复',
    );

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 320)),
    );
    await tester.tap(
      find.byKey(const ValueKey('task-bar-dense0')).hitTestable().first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('完整清单'), findsOneWidget, reason: '双指后短按仍可查看清单');
    expect(
      backend.requests.where((request) => request.method != 'GET'),
      isEmpty,
      reason: '密度手势不发出任何写请求',
    );

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // 双指按在任务条上超过长按阈值并移动，不应进入排期拖动确认。
    final barCenter = tester.getCenter(
      find.byKey(const ValueKey('task-bar-dense0')).hitTestable().first,
    );
    final firstFinger = await tester.startGesture(
      barCenter - const Offset(0, 20),
    );
    final secondFinger = await tester.startGesture(
      barCenter + const Offset(0, 20),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await firstFinger.moveBy(const Offset(0, -50));
    await secondFinger.moveBy(const Offset(0, 50));
    await tester.pump(const Duration(milliseconds: 50));
    await firstFinger.up();
    await secondFinger.up();
    await tester.pumpAndSettle();
    expect(find.text('确认调整排期'), findsNothing, reason: '双指不触发长按改期');
    expect(
      backend.requests.where((request) => request.method != 'GET'),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('密度偏好按本人和不同下属隔离', (tester) async {
    await pumpDense(tester);
    final center = tester.getCenter(monthList());
    await pinch(tester, center, startGap: 80, endGap: 260);
    final own = await AppPreferences.load('u1');
    expect(double.parse(own.getString('calendar.weekHeight')!), greaterThan(86));

    await pumpDense(tester, personId: 'p1');
    expect(
      find.text('+2'),
      findsWidgets,
      reason: '另一位人员不继承本人放大的周高',
    );
    final first = await AppPreferences.load('u1', calendarPerson: 'p1');
    expect(first.getString('calendar.weekHeight'), isNull);
    expect(tester.takeException(), isNull);
  });
}
