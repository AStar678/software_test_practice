# Implementation Notes

- Change — `refine-task-calendar-admin-and-demo`
- Schema — spec-driven, local planning store
- Implementation root — `/Users/watuji/MyGitDev/software_test_practice` (backend, flutter, admin, admin.html)
- Updated — 2026-12-24T18:10:46+08:00
- Implementation revision — `fe8b4d9246cfb2c73181d796c8d0ad6ad582ca74`, dirty worktree, no commit. The existing `flutter/ios-simulator.md` edit was left alone.
- Progress — 19/19 tasks complete this session. Independent verification is still required.

## Implementation map

Paths below use Java root `backend/src/main/java/cn/pandora`, Flutter feature root `flutter/lib/features` and widget test root `flutter/test/features`.

| Task and scenario | Code and evidence |
| --- | --- |
| 1.1–1.3 table visibility and all-day detail | `task/TaskService.java` reads the authorized parent's current version from the existing batch after paging and redaction. `tasks/domain/task_record.dart`, `tasks/presentation/task_{table,detail}_page.dart`, `task_table_ui_test.dart`, `backend/scripts/check_final_demo.py`. Missing legacy titles use a dash. |
| 1.4 ordered tags | `tags/presentation/tag_selector.dart` keeps catalogue order and reserves checkmark space. `work_logs/presentation/work_logs_page.dart` projects saved tags in selected order. See `tags_ui_test.dart`, `task_form_test.dart`, `work_logs_ui_test.dart` and seeded tag reads. |
| 2.1–2.2 month boundaries | `schedule/presentation/task_calendar_page.dart` omits controls within equal-width outer cells. `calendar_pinch_test.dart` anchors December on Dec 1. `task_calendar_drag_ui_test.dart` computes the blank from neighboring real cells. Week, holiday and daily-item regressions ran in the full suite. |
| 2.3 reentry and writes | `tasks/presentation/task_providers.dart`, `task_detail_page.dart` and `tasks/data/tasks_api.dart`. Route invalidation, disposal, account epochs and live provider checks protect rendering and ETags. The separate CRM projection cannot overwrite the task ETag. See external approval/rejection and delayed response cases in `task_table_ui_test.dart`. |
| 3.1–3.2 independent indicators | `TaskService.approvals` counts after live routing before slicing. `approvals/data/approvals_api.dart` accepts count and cursor variants. `shell/entry_badges.dart` integrates home, Me, schedule, notifications and approvals. `entry_badges_test.dart`, `check_final_demo.py` and the two-session test cover paging, failure, account change, reassignment and decision. The authenticated test harness starts at its declared epoch synchronously. |
| 4.1–4.3 PC | `AdminEntryController.java`, `backend/README.md`, `admin.html`, `admin/{core,company,organization,hr,store-import}.js`. Tab generation guards reads including POST searches. Account, plan and time drafts survive refresh. HR prompts before discarding a file. `backend/scripts/check_admin_tabs.js` and `check_demo_roles_browser.js` run against packaged assets. |
| 5.1–5.2 grants | `crm/crm_grants_page.dart`, `crm_workspace_test.dart`. 320 and 390 logical pixels at 1.4 text scaling, two employees, field and scope payloads. Existing dependency and validity checks remain in place. |
| 6.1–6.4 isolated seed | `seed/DemoSeed.java`, `backend/scripts/{prepare_demo,check_final_demo,check_database,check_apply_simplify_store_crm_final}.py`. Manifest 11, D−2 via ordinary backfill, D−3/D−4 historical at 17:00 Shanghai time. Ordered log references use seed keys. Six first colours, 21 additional companies, completion of the CRM-linked task through normal approval. User approved recognizing exactly six single-column source dictionary references in the integrity check. The valid large grant fixture now sizes its customer subset to stay within 600 rows. |
| 7.1 live workflow | `backend/scripts/check_calendar_sessions.py` and `flutter/test/integration/calendar_sessions_test.dart` use two authenticated sessions and Flutter scopes on an isolated JAR. The test transport forwards requests via curl. After approval the badge clears and reentry from the same calendar list restores the new title and edit action. |

## Checks run

All results below are from this session on the dirty revision above. Flutter 3.47.9, Java 21, project MySQL on loopback port 13306, installed Chrome and curl. Used temporary databases owned by the scripts. Started the initially stopped project MySQL using `scripts/service.py start mysql` and the existing project datadir. Restored the stopped state with `python3 scripts/service.py stop mysql` from backend.

| Working directory | Command | Result and evidence |
| --- | --- | --- |
| backend | `mvn -o package` | Initial sandbox denied local test sockets. Rerun passed all 305 tests, 0 skipped, built JAR. See `/private/tmp/refinemvn3` and `target/surefire-reports`. |
| backend | `python3 scripts/check_final_demo.py` | Initial server unavailable. First isolated run exposed inconsistent seeded completion and six global dictionary references. After fixes, 141 checks passed including repeat preparation, 8 new logs retained, role browsers, count transfer and parent revocation. See `output/task-creation-refinement/final-demo.json` under project root and `/private/tmp/refinedemo`. |
| backend/scripts | `python3 -c "import check_apply_simplify_store_crm_final as c; c.OUTPUT=c.RUNTIME/'refine-crm.json'; c.main()"` | Initial cross-product exceeded the 600-row API limit. Rerun passed 29 checks including real workbook matching and reimport. Report in `backend/.runtime/refine-crm.json`. |
| flutter | `flutter test --no-pub -r expanded test/features/task_table_ui_test.dart test/features/calendar_pinch_test.dart test/features/tags_ui_test.dart` | Before the detail fix both external decisions incorrectly kept 待审核. Other 30 passed. See `/private/tmp/refine1`. |
| flutter | `flutter test --no-pub -r expanded test/features/calendar*test.dart test/features/task_calendar*test.dart test/features/crm_workspace_test.dart` | Intermediate run 117 passed, 1 stale placeholder locator failed. Fixed and rerun in full suite. Earlier failures included asynchronous fixture epoch, collapsed employee list and a badge test awaiting fake time. |
| flutter | `flutter test --no-pub -r expanded` | Initial badge test stalled and was interrupted. A later test skip type error was fixed. Final 409 passed, 33 environment-dependent tests skipped here and run separately below. See `/private/tmp/refine5`. |
| flutter | `flutter analyze --no-pub` | Final nonzero with four pre-existing info-level diagnostics, no errors or warnings. `integration_test/android_performance_test.dart` lines 1, 95, 102 and `test_driver/android_performance_driver.dart` line 13. See `/private/tmp/refineanalysis5`. |
| backend | `python3 scripts/check_calendar_sessions.py` | Passed 1 dedicated Flutter test. See `/private/tmp/refinesessions5`. |
| backend | `FLUTTER_BIN=/opt/homebrew/bin/flutter python3 scripts/run_flutter_acceptance.py --output .runtime/refine-flutter` | All 32 real-backend tests passed. Additional managed suite passed 4 of 5, overall command nonzero. See `.runtime/refine-flutter/flutter-integration-summary.json` and JSONL logs. |
| project root | `git diff --check`, `openspec validate refine-task-calendar-admin-and-demo --strict`, `openspec instructions apply --change refine-task-calendar-admin-and-demo --json` | Clean whitespace, valid change, all_done. |

## Verification reminders

- The extra managed J11/J28 case at `flutter/tool/tests/managed_backend_test.dart:283` returned HTTP 400. It submits deactivation and business transfers through the structure-only endpoint. Compare `admin/OrganizationPlans.java:saveStructure`. Offboarding is excluded by the proposal. No lifecycle behavior or test was changed.
- For the two-session check keep port 8080 free. Verify rejected changes and loss of access separately from the live approval path. Widget tests simulate failures and reordered responses.
- Browser automation checks requests on each tab, filtering, stale search, retry, account draft and external personnel data. It does not independently mutate every tab's source in another session. Check dirty organization plans and HR file prompts interactively. Narrow grant coverage uses widget layout checks, not pixel comparisons.
- Use a fresh isolated demo database for manifest 11. Older prepared versions remain protected. Do not point rebuild scripts at any business database.
