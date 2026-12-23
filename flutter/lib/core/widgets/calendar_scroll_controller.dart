import 'package:flutter/widgets.dart';

/// Keeps the visible month anchored when content before it is inserted or removed.
class CalendarScrollController extends ScrollController {
  double _windowShift = 0;

  void shiftWindowBy(double offset) {
    _windowShift = offset;
    (position as _CalendarScrollPosition).requestLayout();
  }

  void clearWindowShift() => _windowShift = 0;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _CalendarScrollPosition(
    controller: this,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _CalendarScrollPosition extends ScrollPositionWithSingleContext {
  _CalendarScrollPosition({
    required this.controller,
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final CalendarScrollController controller;

  // The viewport listens to the position. Request layout even when the
  // inserted and removed months leave its overall extent unchanged.
  void requestLayout() => notifyListeners();

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final shift = controller._windowShift;
    if (shift != 0) {
      controller.clearWindowShift();
      final target = (pixels + shift).clamp(minScrollExtent, maxScrollExtent);
      if (target != pixels) {
        // Let layout correct the offset and notify the current scroll activity
        // of the new dimensions. A fling resumes with its current velocity.
        correctBy(target - pixels);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
