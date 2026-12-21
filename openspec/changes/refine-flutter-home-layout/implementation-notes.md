# Implementation Notes

- Change: `refine-flutter-home-layout`
- Schema: `spec-driven`
- Store: local repository
- Implementation roots: `C:/Users/20943/Desktop/software_test_practice/flutter`
- Updated: 2026-12-21T17:44:28+08:00
- Implementation revision: `9061da06`, dirty worktree (prior simplify-store-crm edits also remain in the worktree).
- Progress: 3/5 tasks complete. User requested chapter 1 only. Chapter 2 remains pending.

## Implementation Map

| Task / requirement / scenario | Code and tests | Decisions / context |
| --- | --- | --- |
| 1.1 Dynamic home viewport, no bottom spacer | `flutter/lib/features/home/presentation/home_page.dart`; `flutter/test/features/home_web_parity_test.dart` | Uses a final SliverFillRemaining with a scroll body, inside the existing SafeArea and outer CustomScrollView. It gives the daily-items section the currently available paint extent while retaining the outer scrolling extent for the top cards. A MultiChildLayoutDelegate measures the toolbar at its natural wrapping height, retains the 8dp gap, and allocates the remaining finite height to the calendar. ClipRect handles a temporarily incomplete toolbar when the preceding cards occupy the viewport. The old half-screen max and terminal 24dp box are removed. Widget tests assert initial section bottom and fully scrolled inner calendar bottom against the actual navigation bar, including short top cards and a 320x568 1.5x font case. |
| 1.2 Actual date viewport and independent scrolling | `flutter/lib/features/daily_items/presentation/daily_items_calendar.dart`; `flutter/test/features/daily_calendar_web_parity_test.dart`; `flutter/test/features/home_web_parity_test.dart` | Removes CalendarMetrics.viewportHeight. Calendar uses finite parent constraints, clipped weekday header and actual remaining date viewport for visible week rendering. Refresh only visits visible months; no viewport means no refresh. Existing date hit mapping uses the real viewport RenderBox. Edge scroll thresholds adapt to short heights without overlap, while real week and lane metrics are retained. When only a partial week is visible, anchor capture uses that week and its true offset. Existing month navigation, refresh, drag confirmation, identity guards and persistence remain. Tests exercise a 74dp date viewport, hit testing and a cross-day drag, full-height cross-year edge scrolling, resize persistence, month controls, independent scrolling and header-origin downward scroll return. |
| 1.3 Notification menu divider | `flutter/lib/features/shell/destination_pages.dart`; `flutter/test/features/navigation_context_test.dart` | Adds the same 1dp Divider inside the existing Android conditional immediately before the push ListTile. The existing divider after notification/push remains. Tests assert menu child ordering for Android and iOS, including the absence of a duplicate divider when push is hidden. |

## Checks Run

| Command | Working directory / setup | Result / evidence |
| --- | --- | --- |
| `flutter test --no-pub test/features/home_web_parity_test.dart test/features/daily_calendar_web_parity_test.dart test/features/daily_items_ui_test.dart test/features/navigation_context_test.dart` | `flutter`, existing pub package cache | PASS 27 tests. `backend/.runtime/refine-home-chapter1-tests.log` |
| `flutter analyze --no-pub lib/features/home/presentation/home_page.dart lib/features/daily_items/presentation/daily_items_calendar.dart lib/features/shell/destination_pages.dart test/features/home_web_parity_test.dart test/features/daily_calendar_web_parity_test.dart test/features/navigation_context_test.dart` | `flutter` | PASS no issues. `backend/.runtime/refine-home-chapter1-analyze.log` |
| `flutter test --no-pub` | `flutter` | PASS 397 passed, 32 skipped, 0 failures. `backend/.runtime/refine-home-chapter1-full-tests.log` |
| `openspec validate refine-flutter-home-layout --strict` | repo root | PASS |
| `git diff --check` | repo root | PASS |

Initial targeted tests passed the dynamic home and calendar cases; two new platform tests initially failed Flutter's debug variable reset invariant. Restoring the platform override in a finally block resolved both, and all final targeted/full tests passed.

## Verification Reminders

- Chapter 2 was outside this apply request. The targeted widget checks needed for chapter 1 have also updated the obsolete half-screen assertions, but the chapter-2 acceptance task checkboxes remain unchecked. No manual real Flutter page/device review or independent verification has been performed.
- At the initial home offset, a tall top card or large toolbar can occupy most/all of the viewport. The last sliver grows during the outer scroll; it must remain scrollable even while the available date height is zero. At the outer bottom the date viewport fills the remaining height under the actual toolbar without the trailing spacer.
- Test with real Flutter navigation chrome and device/system safe-area insets during chapter 2. Observe date-list scrolling versus header dragging, screen rotation/resizing, and the menu on a supported Android target as well as a platform with push hidden.
- The full widget/unit run skipped 32 tests that require separate integration setup. No backend changes were needed.
