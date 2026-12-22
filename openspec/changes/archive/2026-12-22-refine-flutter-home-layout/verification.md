# Implementation Verification

- Change: refine-flutter-home-layout
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-22T12:10:33+08:00
- Implementation roots: /Users/watuji/MyGitDev/software_test_practice/flutter (inside the repository-local planning root /Users/watuji/MyGitDev/software_test_practice)
- Verified revision: `5e41d5c97917c4c4fc95d601b2d7ea55f5dfe823` (clean worktree before verification)

## Summary

独立验证通过。每日事项在初始位置和首页滚动末尾均按可用内容视口伸展，短屏大字情况下日期工具栏可操作，内外滚动、日期命中及事项改期测试通过。Android 条件式菜单分隔线和 iOS 隐藏推送入口的布局符合规范。原生 iPhone 17e 模拟器测试、68 项针对性测试、397 项全量 widget/unit 测试通过。

全项目分析返回 4 条既有 Android 性能测试脚本 info 级 lint，变更相关的 15 个 Dart 文件分析无问题。32 项真实演示后端联调测试因服务未运行而跳过。本变更仅调整 Flutter 布局，业务写入、权限及数据接口回归以 fixture 测试佐证。原生 Android 宿主、实际设备旋转和真实后端联调未执行，Android 菜单分支由 widget 测试及 iOS 模拟器平台覆盖验证，视口变化由 widget 测试验证。以上为剩余验收边界，无本变更的待修复发现。

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| `proposal.md`, `design.md`, `tasks.md`, `specs/pandora-requirements-aligned-prototype/spec.md` (under selected change) | All four artifacts loaded from current OpenSpec apply context. Status complete, 5/5 tasks checked. |
| `openspec/specs/pandora-requirements-aligned-prototype/spec.md` | Compared the previous 50% requirement with the delta requirement. |
| `flutter/lib`, `flutter/test`, `flutter/integration_test`, `flutter/test_driver`, Flutter manifests and configuration | Current HEAD, including adaptive layout commit `05c25e0` and native acceptance sources added after `b81354a`. |
| Repository-wide tracked and non-ignored untracked inputs, including all Flutter and OpenSpec sources, dependency lockfiles, current controlling artifacts and existing backend/Web sources | 1,036 files in `verification-state.json`. |
| Local execution environment | Flutter 3.47.9 stable, Dart 3.13.7, framework `c197ca5199e9ee5661e865596c9c07294dfab51c`, iPhone 17e / iOS 27.2 simulator. Existing package/build caches used with `--no-pub`. |

Full first-run verification. No previous verification report or state existed, so no prior independent evidence was reused. The apply handoff and its screenshots were reviewed as supplemental inputs. The repository root includes the implementation and planning roots. Snapshot exclusions cover historical audit/notebook artifacts, ignored runtime outputs, and generated build/cache directories. The script automatically excludes workflow report/handoff/state files.

Capture command (repository root, identical before and after except output filename):

```sh
python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture \
  --root "$PWD" \
  --exclude 'audit/*' --exclude 'notebooks/*' --exclude 'output/*' \
  --exclude 'flutter/build/*' --exclude 'flutter/.dart_tool/*' \
  --exclude 'backend/.runtime/*' --exclude 'backend/target/*' \
  --output /tmp/refine-flutter-home-layout-before.json
# Repeat capture with --output /tmp/refine-flutter-home-layout-after.json.
python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py compare \
  /tmp/refine-flutter-home-layout-before.json /tmp/refine-flutter-home-layout-after.json
```

Both captures produced 1,036 files and the same SHA-256. Compare exited 0, with `"changed": false`. After-check snapshot copied to `verification-state.json`.

- Snapshot SHA-256: `08687f8513d41658e3f0abd9a0bb103ba98311e06ed4469207c5d2bf64dd14b5`.
- Excluded screenshots reviewed visually below. They are supplemental visual evidence, and the snapshot establishes the current code and planning basis for the independent executable checks.

## Apply Handoff Review

Read `implementation-notes.md` in full. It identifies this change, its local Flutter project and schema correctly. Its dirty `b81354a` baseline is historical. Current HEAD includes the previously dirty native acceptance sources and task updates and was clean. The implementation map was checked against the files and `05c25e0` diff. Claims of passing historical commands were independently rerun on this basis.

| Reminder | Disposition |
| --- | --- |
| Chapter 2 tasks 2.1 and 2.2 completed, awaiting independent verification | Confirmed by independent focused/full widget runs, targeted analysis and the iPhone simulator run below. |
| Tall cards or wrapping toolbar can leave zero date height initially. Outer scrolling must recover the viewport and fill to navigation. | Confirmed by three real widget-tree geometry/gesture cases in `home_web_parity_test.dart` and native acceptance. Inspected zero-height path: `SliverFillRemaining` retains outer scroll extent, header is measured at natural height, calendar height clamps at zero, weekday height clamps to available height. Calendar's capture, refresh and edge-scroll guards accept zero viewport. Exact zero-height initial card case was inspected statically. |
| iOS native safe area, dual scrolling, Android menu override, no Android device/rotation/live backend evidence in apply. | Independently reran iOS simulator integration test and inspected four saved apply screenshots. Android/iOS widget tests assert divider ordering. Widget resize/rebuild test checks anchor retention. No native Android, device rotation or live backend evidence; the requested Dart layout behavior is exercised directly. |
| 32 real-backend tests skipped and no backend implementation required. | Confirmed 32 explicit skip messages in the full run, caused by unavailable local demo backend. Reviewed layout-diff scope and unchanged daily-item provider/API and persistence code. Unrelated CRM/backend changes in the same repository are attributable to other changes. |
| Full analysis reports four old info-level lints. | Independently reproduced the same four diagnostics and confirmed the two files are identical to pre-layout revision `9061da0`; last change to them was `7964ce3`. All relevant sources analyzed cleanly. |
| Native stats fixture lacks AI-job endpoint and produces HTTP 500. | Independently reproduced the fixture response while native navigation assertions and test passed. AI generation is outside the layout acceptance scope. |

## Checks

Commands below run from `flutter/` unless otherwise marked. Each result is from this verification round.

| Command or inspection | Result | Notes |
| --- | --- | --- |
| Repository root: `openspec status --change refine-flutter-home-layout --json`, `openspec instructions apply --change refine-flutter-home-layout --json` | PASS | Schema spec-driven, local planning, complete artifacts, state all_done. |
| Repository root: `openspec validate refine-flutter-home-layout --type change --strict --json --no-interactive` | PASS | Exit 0, valid true, zero issues. |
| Focused widget command below | PASS | Exit 0, 68 passed, no skips or failures. Includes direct geometry assertions, hit tests, actual gestures, route transitions, fixture persistence assertions, profile/title and task regressions. |
| `flutter --no-version-check test --no-pub --reporter expanded` | PASS | Exit 0, 397 passed, 32 skipped, 0 failed. The 32 live-backend tests explicitly reported local demo backend unavailable. |
| `flutter --no-version-check analyze --no-pub` | Existing diagnostics | Exit 1, exactly four info-level issues in unchanged `integration_test/android_performance_test.dart` (1:8 unnecessary_import, 95:11 and 102:9 curly_braces_in_flow_control_structures) and `test_driver/android_performance_driver.dart` (13:9 curly_braces_in_flow_control_structures). |
| Focused analysis command below | PASS | Exit 0, 15 items, no issues. Covers changed implementation, tests, native test/driver and relevant existing regression tests. |
| `flutter --no-version-check test --no-pub -d 47422FC9-58ED-4BAF-99CA-D2A2B4702A55 integration_test/home_layout_acceptance_test.dart --reporter expanded` | PASS | Exit 0, Xcode build succeeded, native test 1/1 passed. Real iOS Flutter render tree and safe-area geometry, inner scroll, header drag, month/today/add/day actions, five main destinations, both menu conditions. Test-only API fixtures. |
| Visual review of `output/refine-flutter-home-layout/{home-initial,home-calendar-bottom,me-native,me-android-layout}.png` | PASS | Existing apply screenshots reviewed independently, initial and fully scrolled calendar extends to navigation boundary, toolbar visible, normal navigation selection, Android-condition divider after notification matches remaining menu separators, iOS single divider before password. Native test was rerun separately without overwriting these images. |
| Repository root: `git diff --check`, source/test inspection, before/after snapshot compare | PASS | No implementation or planning input changed during verification. |

Initial sandboxed Flutter command could not write SDK engine stamps. The corresponding commands were rerun with local SDK access and `--no-version-check`. The simulator was already booted. No dependency downloads or live backend operations were required.

Focused test reproduction:

```sh
flutter --no-version-check test --no-pub \
  test/features/home_web_parity_test.dart \
  test/features/daily_calendar_web_parity_test.dart \
  test/features/daily_items_ui_test.dart \
  test/features/task_calendar_drag_ui_test.dart \
  test/features/calendar_drag_test.dart \
  test/features/navigation_context_test.dart \
  test/features/app_navigation_test.dart \
  test/features/page_chrome_test.dart \
  test/features/task_form_test.dart \
  test/features/task_detail_layout_test.dart --reporter expanded
```

Focused analysis reproduction:

```sh
flutter --no-version-check analyze --no-pub \
  lib/features/home/presentation/home_page.dart \
  lib/features/daily_items/presentation/daily_items_calendar.dart \
  lib/features/shell/destination_pages.dart \
  test/features/home_web_parity_test.dart \
  test/features/daily_calendar_web_parity_test.dart \
  test/features/navigation_context_test.dart \
  test/features/daily_items_ui_test.dart \
  test/features/task_calendar_drag_ui_test.dart \
  test/features/calendar_drag_test.dart \
  test/features/app_navigation_test.dart \
  test/features/page_chrome_test.dart \
  test/features/task_form_test.dart \
  test/features/task_detail_layout_test.dart \
  integration_test/home_layout_acceptance_test.dart \
  test_driver/home_layout_acceptance_driver.dart
```

For native screenshot reproduction using the repository's existing driver, run `flutter --no-version-check drive --no-pub -d 47422FC9-58ED-4BAF-99CA-D2A2B4702A55 --driver=test_driver/home_layout_acceptance_driver.dart --target=integration_test/home_layout_acceptance_test.dart`. Existing screenshots are stored locally in the ignored output directory.

## Requirement Coverage

All rows refer to the modified requirement **Flutter concise page chrome and calendar labels** in the change delta, plus proposal/design/task constraints. Paths below are relative to `flutter/`.

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Shared Pandora mark on five main destinations, visible navigation names/selection, accessible page names, original operations and secondary route titles. **Keep primary and secondary navigation legible** | `lib/core/widgets/common.dart:29` wraps the same SVG mark in a header Semantics with pageName. All five page titles use it. `lib/features/shell/pandora_shell.dart:29` derives selectedIndex from current branch and retains labels/selected icons. `app_navigation_test.dart` traverses all five branches, notification, event and board/task detail routes and logout/login, checks main marks and secondary titles. Native test traverses branches. Home and Me screenshots show actual selected icons and marks. | PASS |
| Login, task form/detail, tag/assignee controls concise copy, color title and preserved order/time semantics | `page_chrome_test.dart` verifies login hides client subtitle. Inspection of `task_form_page.dart` (scheduling UI, ordered IDs, separate all-day/timed payloads, inline color picker), `task_detail_page.dart`, `assignee_picker.dart` (ordered default and reorder operations), `tag_selector.dart` (selected list order and append/remove), `tag_manage_page.dart` (both palettes headed “颜色”). Original palettes and scheduling/persistence logic retained. `task_form_test.dart`, `task_detail_layout_test.dart`, `assignee_picker_test.dart`, `tags_ui_test.dart`, `task_table_ui_test.dart`, `task_actions_web_parity_test.dart` independently passed in focused/full runs, including actual ordered assignee details, all-day display, tag removal payload and deleted tag state. | PASS |
| Toolbar fits narrow large-font layout and remains operable without shrinking touch targets. **Keep primary and secondary navigation legible** and **Scroll the home dashboard without a full-height daily calendar** | `home_page.dart:347` wrapping header unchanged from pre-layout revision (36dp minimum icon and button constraints preserved). `home_web_parity_test.dart` tests 390×640 / 1.0, 320×568 / 1.5, 390×844 / 1.0 with safe-area padding. At outer bottom it asserts every toolbar target rect inside section, hit-testable, no exception and actually taps previous, next, today, month picker and add. Main title and toolbar drag targets exercised. | PASS |
| Day title date only, optional manager row. **Keep primary and secondary navigation legible** | `daily_items_day_page.dart`, `profile_pages.dart:146,219`. `page_chrome_test.dart` asserts “11月10日” only, profile hides manager for null and displays actual manager when supplied. Home geometry cases tap 2026-11-10 and assert selected route date. Native test repeats day navigation. | PASS |
| Initial viewport below upper cards filled, outer full-scroll bottom at NavigationBar top, exclude bars/insets, remove 50% cap, two-week cap and 24dp trailing gap. **Scroll the home dashboard without a full-height daily calendar**, task 1.1 | `home_page.dart:72-144, 162-187` uses existing SafeArea, outer scroll, last SliverFillRemaining and finite actual remaining height; old cap and trailing spacer removed. `daily_items_calendar.dart:506-570` assigns remaining height after weekdays. Three home cases assert viewport top AppBar bottom, viewport bottom NavigationBar top, initial section bottom equals viewport bottom (short-card case exceeds half), outer-bottom section fills viewport and date list bottom matches within 0.01 logical dp. Native test asserts initial section bottom and final date list bottom match navigation bar; existing screenshots corroborate. | PASS |
| Independent continuous date scrolling, return to cards by downward gesture from title or date controls. **Scroll the home dashboard without a full-height daily calendar**, tasks 1.1–1.2 | `home_web_parity_test.dart` gestures advance date anchor/inner offset with outer fixed at max; downward gestures on title and Today restore outer offset 0 while preserving inner position and make both cards hit-testable. Native test repeats date-list scroll and title return. Outer RefreshIndicator and tab refresh continue calling home and visible dates; app navigation test confirms home reselect fetch. | PASS |
| Actual viewport used for month/week rendering, hit test, edge drag, anchor and refresh, including short or resized windows. Design and task 1.2 | `daily_items_calendar.dart:204-238,281-322,353-375,506-570,685-695`. Viewport dimension drives anchor capture, visible weeks and refresh, real RenderBox drives date hit, edge threshold limited to one-third of actual height. `daily_calendar_web_parity_test.dart` verifies 74dp viewport (100 minus weekdays), visible date tap and cross-day drag preview/cancel, 850dp window/render bounds, two-way cross-year loads, refresh and resize/rebuild offset, cross-year edge scroll and actual write/anchor. Zero-height guards inspected as in handoff review. | PASS |
| Same-style divider between notification and Android push, single divider when push hidden, other rows remain. **Separate notification menu items**, task 1.3 | `destination_pages.dart:140-171` adds `Divider(height: 1)` within Android condition, followed by existing divider before change password. `navigation_context_test.dart:124-151` checks menu child ordering and height for Android/iOS, absence of push and duplicate separator on iOS. Native test runs iOS condition and Android platform override; independently reviewed both menu screenshot layouts. | PASS |
| Preserve daily-item data, completion, drag, date handling and other navigation, per proposal/design non-goals and task 2.2 | `daily_items_ui_test.dart` verifies completion without opening detail and refresh, pagination/dedup and error retry; `daily_calendar_web_parity_test.dart` verifies real pointer hit and cross-month/year drag, confirm/cancel, interruption, stale identity, success/retry idempotency and conflict. Existing provider/API paths preserved in layout diff. Task drag and five-branch navigation tests passed. Native run covers add form, date route, month controls and branches. | PASS |
| Acceptance tasks 2.1 and 2.2 | Focused 68 tests, full 397 passes, relevant analysis clean, independently rerun native acceptance and visual review. | PASS |

