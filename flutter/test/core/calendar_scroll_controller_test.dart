import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/widgets/calendar_scroll_controller.dart';

void main() {
  testWidgets('correcting the month window preserves an active fling', (
    tester,
  ) async {
    const monthHeight = 700.0;
    final controller = CalendarScrollController();
    addTearDown(controller.dispose);
    late StateSetter updateWindow;
    var months = 12;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            updateWindow = setState;
            return ListView.builder(
              controller: controller,
              itemExtent: monthHeight,
              itemCount: months,
              itemBuilder: (context, index) => const SizedBox(),
            );
          },
        ),
      ),
    );
    controller.jumpTo(2 * monthHeight);
    await tester.pump();
    await tester.fling(find.byType(ListView), const Offset(0, 250), 2000);
    await tester.pump();
    final before = controller.offset;
    updateWindow(() {
      months++;
      controller.shiftWindowBy(monthHeight);
    });
    await tester.pump();
    final shifted = controller.offset;
    expect(shifted, closeTo(before + monthHeight, 1));
    await tester.pump(const Duration(milliseconds: 32));
    await tester.pump(const Duration(milliseconds: 32));
    expect(controller.offset, lessThan(shifted - 1));
    await tester.pumpAndSettle();
  });
}
