# Implementation Notes

- Change: `refine-flutter-home-layout`
- Schema: `spec-driven`
- Store: local repository
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice/flutter (current session); previous Windows implementation root: C:/Users/20943/Desktop/software_test_practice/flutter`
- Updated: 2026-12-22T11:09:17+08:00
- Implementation revision: `b81354a`, dirty worktree (chapter 2 task and native acceptance test edits); historical chapter 1 revision `9061da06`.
- Progress: 5/5 tasks complete. Chapter 2 acceptance completed using widget tests and an iPhone simulator with test fixture responses.

## Implementation Map

| Task / requirement / scenario | Code and tests | Decisions / context |
| --- | --- | --- |
| 1.1 Dynamic home viewport, no bottom spacer | `flutter/lib/features/home/presentation/home_page.dart`; `flutter/test/features/home_web_parity_test.dart` | Uses a final SliverFillRemaining with a scroll body, inside the existing SafeArea and outer CustomScrollView. It gives the daily-items section the currently available paint extent while retaining the outer scrolling extent for the top cards. A MultiChildLayoutDelegate measures the toolbar at its natural wrapping height, retains the 8dp gap, and allocates the remaining finite height to the calendar. ClipRect handles a temporarily incomplete toolbar when the preceding cards occupy the viewport. The old half-screen max and terminal 24dp box are removed. Widget tests assert initial section bottom and fully scrolled inner calendar bottom against the actual navigation bar, including short top cards and a 320x568 1.5x font case. |
| 1.2 Actual date viewport and independent scrolling | `flutter/lib/features/daily_items/presentation/daily_items_calendar.dart`; `flutter/test/features/daily_calendar_web_parity_test.dart`; `flutter/test/features/home_web_parity_test.dart` | Removes CalendarMetrics.viewportHeight. Calendar uses finite parent constraints, clipped weekday header and actual remaining date viewport for visible week rendering. Refresh only visits visible months; no viewport means no refresh. Existing date hit mapping uses the real viewport RenderBox. Edge scroll thresholds adapt to short heights without overlap, while real week and lane metrics are retained. When only a partial week is visible, anchor capture uses that week and its true offset. Existing month navigation, refresh, drag confirmation, identity guards and persistence remain. Tests exercise a 74dp date viewport, hit testing and a cross-day drag, full-height cross-year edge scrolling, resize persistence, month controls, independent scrolling and header-origin downward scroll return. |
| 1.3 Notification menu divider | `flutter/lib/features/shell/destination_pages.dart`; `flutter/test/features/navigation_context_test.dart` | Adds the same 1dp Divider inside the existing Android conditional immediately before the push ListTile. The existing divider after notification/push remains. Tests assert menu child ordering for Android and iOS, including the absence of a duplicate divider when push is hidden. |

| 2.1 Chapter 2 widget and analysis acceptance | Existing `flutter/test/features/home_web_parity_test.dart`, `daily_calendar_web_parity_test.dart`, `daily_items_ui_test.dart`, `task_calendar_drag_ui_test.dart`, `calendar_drag_test.dart`, `navigation_context_test.dart`, `app_navigation_test.dart` | Re-ran existing geometry, short-screen and large-font, scroll, navigation, completion and drag regressions. |
| 2.2 Actual Flutter page acceptance | `flutter/integration_test/home_layout_acceptance_test.dart`; `flutter/test_driver/home_layout_acceptance_driver.dart` | Native iPhone 17e viewport, real Flutter widget tree with test-only fixture responses, no production data mutation. Captures initial and fully scrolled home, native menu and Android menu condition. Tests date-list scrolling, header drag, month controls, today, add form and day route, then company/log/statistics/me navigation. |

## Historical Checks Run (chapter 1, Windows)

| Command | Working directory / setup | Result / evidence |
| --- | --- | --- |
| `flutter test --no-pub test/features/home_web_parity_test.dart test/features/daily_calendar_web_parity_test.dart test/features/daily_items_ui_test.dart test/features/navigation_context_test.dart` | `flutter`, existing pub package cache | PASS 27 tests. `backend/.runtime/refine-home-chapter1-tests.log` |
| `flutter analyze --no-pub lib/features/home/presentation/home_page.dart lib/features/daily_items/presentation/daily_items_calendar.dart lib/features/shell/destination_pages.dart test/features/home_web_parity_test.dart test/features/daily_calendar_web_parity_test.dart test/features/navigation_context_test.dart` | `flutter` | PASS no issues. `backend/.runtime/refine-home-chapter1-analyze.log` |
| `flutter test --no-pub` | `flutter` | PASS 397 passed, 32 skipped, 0 failures. `backend/.runtime/refine-home-chapter1-full-tests.log` |
| `openspec validate refine-flutter-home-layout --strict` | repo root | PASS |
| `git diff --check` | repo root | PASS |

Initial targeted tests passed the dynamic home and calendar cases; two new platform tests initially failed Flutter's debug variable reset invariant. Restoring the platform override in a finally block resolved both, and all final targeted/full tests passed.

## Verification Reminders

- Chapter 2 task 2.1 is complete in the current session. Task 2.2 is complete with simulator screenshots and native test evidence below. No independent verification has been performed.
- At the initial home offset, a tall top card or large toolbar can occupy most/all of the viewport. The last sliver grows during the outer scroll; it must remain scrollable even while the available date height is zero. At the outer bottom the date viewport fills the remaining height under the actual toolbar without the trailing spacer.
- The native iPhone 17e run checked actual navigation chrome and safe-area insets, date scrolling, header dragging and both menu conditions. Native Android host-specific behavior, rotation and live backend integration remain unverified in this session; Android menu condition was explicitly overridden on iOS and checked in widget tests.
- The full widget/unit run skipped 32 tests that require separate integration setup. No backend changes were needed.

## Current Session Checks (2026-12-22, macOS)

| Command | Working directory / setup | Result / evidence |
| --- | --- | --- |
| `flutter --no-version-check test --no-pub test/features/home_web_parity_test.dart test/features/daily_calendar_web_parity_test.dart test/features/daily_items_ui_test.dart test/features/task_calendar_drag_ui_test.dart test/features/calendar_drag_test.dart test/features/navigation_context_test.dart test/features/app_navigation_test.dart --reporter expanded` | `flutter/`, existing SDK and package cache | PASS 50 tests. |
| `flutter --no-version-check analyze --no-pub` | `flutter/` | Exit 1: four existing info-level lints in `integration_test/android_performance_test.dart` (lines 1, 95, 102) and `test_driver/android_performance_driver.dart` (line 13). |
| `flutter --no-version-check analyze --no-pub lib/features/home/presentation/home_page.dart lib/features/daily_items/presentation/daily_items_calendar.dart lib/features/shell/destination_pages.dart test/features/home_web_parity_test.dart test/features/daily_calendar_web_parity_test.dart test/features/navigation_context_test.dart test/features/daily_items_ui_test.dart test/features/task_calendar_drag_ui_test.dart test/features/calendar_drag_test.dart test/features/app_navigation_test.dart` | `flutter/` | PASS no issues. |

The first test command was blocked by SDK cache permissions and the first escalated run stalled in the SDK's `git fetch --tags` startup version check. Retried with escalation and `--no-version-check`. Android SDK is installed, but no AVD exists and `adb devices -l` found no attached device. The iPhone 17e simulator was booted.

| Command | Working directory / setup | Result / evidence |
| --- | --- | --- |
| `flutter --no-version-check drive --no-pub -d 47422FC9-58ED-4BAF-99CA-D2A2B4702A55 --driver=test_driver/home_layout_acceptance_driver.dart --target=integration_test/home_layout_acceptance_test.dart` | `flutter/`, iPhone 17e iOS 27.2 simulator, test fixture adapter | PASS twice (second run includes main navigation, month/today/add/day-entry actions); `All tests passed.` Final screenshots in `output/refine-flutter-home-layout/`: `home-initial.png`, `home-calendar-bottom.png`, `me-native.png`, `me-android-layout.png`. Visually reviewed the screenshots: calendar extends to navigation bar, notification menu condition and existing divider style visible. Native run uses iOS with explicit Android target-platform override for the Android menu screenshot. The unrelated statistics AI request `/ai-jobs` returned fixture 500; AI service is outside this layout check. |
| `flutter --no-version-check analyze --no-pub integration_test/home_layout_acceptance_test.dart test_driver/home_layout_acceptance_driver.dart` | `flutter/` | PASS no issues. |
| `openspec validate refine-flutter-home-layout --strict` | repo root | PASS. |
| `git diff --check` | repo root | PASS. |

The original daily-item completion and drag/persistence operations are covered by the passing widget tests using test fixtures. Native acceptance uses test-only responses and does not exercise live backend or Android system push service. There was no available Android emulator or attached phone. Independent verification should take these environment limits into account.
