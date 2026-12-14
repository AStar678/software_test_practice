# Implementation Notes

- Change: `simplify-crm-workspace`
- Schema: `spec-driven`
- Store: local
- Implementation roots: `/home/rmy/桌面/panDuola`, `/home/rmy/桌面/panDuola/backend`, `/home/rmy/桌面/panDuola/flutter`
- Updated: 2026-12-14T13:53:25+08:00
- Implementation revision: `a21e2f4`; dirty worktree with CRM changes and unrelated pre-existing files
- Progress: 15/15 tasks complete

## Implementation Map

| Task / requirement | Code and tests | Decisions / context |
| --- | --- | --- |
| 1.1 profile source, remarks, company sources, follow-up storage | `V51__crm_profile_sources_followups_and_import_actors.sql`, `CrmService`, `CrmCatalog`, `DemoSeed` | Existing customers, source history and task links are preserved; source identities are company scoped and retain Chinese labels. |
| 1.2 import actor principals | V51, `CrmImportService` | Customer/card/detail/batch/alias creators reference company-scoped principals so administrator imports audit the real actor. |
| 1.3 follow-up permissions and API | `CrmPermissions`, `CrmFollowUpService`, `CrmController`, `CrmChapterOnePermissionsTest` | Follow-up read/create are independent from profile/source reads and from old employee write/report authority. |
| 2.1 PC mapping preview/confirm | `V52__crm_pc_import_mapping.sql`, `CrmExcelReader`, `CrmImportService`, `crm-pc-import.js` | Per-batch sheet, name column, source, optional record column, original-row preview, Chinese labels and atomic confirmation. |
| 2.2 PC roles and audit | `CrmImportController`, `CrmPermissions`, `admin.html`, `crm-pc-import.js`, route boundary tests | Admin and founder use role-specific PC routes but the same import service. Administrator lists only its own batches. |
| 2.3 retired Flutter import/template/report entries | `CrmController`, `CrmImportController`, Flutter router/workspace/tests | Old Flutter routes and APIs are unavailable; stored batches/history remain for reconciliation. |
| 3.1 customer details | `flutter/lib/features/crm/crm_customer_page.dart`, `crm_labels.dart`, `crm_workspace_test.dart` | Four ordered sections: basic information, extra information, tasks, follow-ups. Personal/company fields and a readable contact dropdown are implemented. |
| 3.2 source list and record detail | `crm_source_pages.dart`, router additions, `CrmService.cardView` | Source dropdown + “查看”; list shows only sequence numbers; independent vertical record detail; memberships and legacy history remain readable; field labels come from backend metadata. |
| 3.3 CRM-only task projection | `CrmPermissions.canSeeCustomerTask`, `CrmTaskQueryService`, `CrmController`, `crm_task_pages.dart` | `customer_task/read` is separate from ordinary task visibility. CRM list/detail include completed published tasks and exclude unlinked/deleted/unauthorised tasks. Detail preview is limited to one on the customer page. |
| 3.4 follow-up UI | `crm_follow_up_page.dart`, `crm_customer_page.dart`, `CrmFollowUpService` | Detail previews five recent entries with author/time; full page uses a vertical timeline and pagination; add dialog reuses idempotent writes; read/create permissions remain independent. |
| 4.1 grant flow | `crm_grants_page.dart`, `CrmPermissions.grants`, grant API | Home separates “给予授权” and “当前生效授权”; employee/customer/option steps retain choices; date/time controls and name-read warnings are included. |
| 4.2 current active grants | `crm_grants_page.dart`, `CrmPermissions.grants(filters)` | Server filters active validity, employee and customer; client supports employee/customer filtering; revoke invalidates summary and refreshes affected pages. |
| 4.3 localized concise UI | `crm_labels.dart`, CRM pages, `crm-pc-import.js`, `CrmCatalog` | Business labels replace raw keys/statuses on customer, source, task, follow-up, grant and PC import surfaces; internal IDs are not user-visible. |
| 4.4 authority-bound cache | `crm_providers.dart`, customer/list authority keys, widget tests | Customer provider watches account epoch and summary authority; late responses, revocation, expiry and account switching cannot restore lost content. |
| 5.1 cross-end verification | `check_apply_crm_chapter5.py`, `crm_workspace_test.dart`, `DemoSeed` manifest 7, `prepare_demo.py` | Isolated demo prepared twice; PC import through administrator route; founder/granted employee/ungranted employee readback; completed task, follow-up authors and Chinese labels covered. |

## Checks Run

| Command | Working directory / setup | Result / evidence | Run time or revision |
| --- | --- | --- | --- |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 clean test` | `backend`, no DB required | **304 tests passed**, 0 failures/errors | 2026-12-14 12:06 +08:00 |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 test` | `backend`, no DB required | **304 tests passed** | 2026-12-14 13:52 +08:00 |
| `python3 scripts/check_apply_crm_chapter5.py` | `backend`, isolated demo DB port 18245 | **30/30 checks passed**, including manifest 7 repeat, administrator PC import, follow-ups, source labels, completed customer task, active grant filter and ungranted employee denial | 2026-12-14 13:50 +08:00 |
| `/home/rmy/development/flutter/bin/flutter test test/features/crm_workspace_test.dart` | `flutter` | **14 widget tests passed** | 2026-12-14 13:47 +08:00 |
| `/home/rmy/development/flutter/bin/flutter test` | `flutter` | **383 tests passed** | 2026-12-14 13:51 +08:00 |
| `/home/rmy/development/flutter/bin/cache/dart-sdk/bin/dart analyze` | `flutter` | **No issues found** | 2026-12-14 13:47 +08:00 |
| `mvn -B -ntp -DskipTests -Dmaven.repo.local=.runtime/m2 package` | `backend` | JAR build succeeded | 2026-12-14 13:49 +08:00 |
| `./scripts/start-demo.sh` | `backend`, local demo | manifest **7**, migrations current, health `UP`; 11 grants and 6 follow-up logs | 2026-12-14 13:49 +08:00 |
| `git diff --check` | repository | Pass | 2026-12-14 13:50 +08:00 |

## Verification Reminders

- Older `check_apply_crm_chapter2.py` and `check_apply_crm_chapter3.py` still describe retired template-based APIs. They are not current acceptance evidence; chapter 5 now covers the PC mapping/import flow through `/api/v1/admin/crm/imports`.
- PC import, grants and Flutter pages were exercised through real-service API checks and Flutter widget tests, not a full interactive Chrome/Android walkthrough in this session.
- Real browser narrow-screen and screen-reader checks remain useful before release; `dart analyze` is clean.
- Demo manifest is now **7**; existing manifest-6 databases require an explicit rebuild or a new isolated database.
- The working tree still contains unrelated `.vscode`/launch configuration and prior delivery artifacts; do not mix them into this change.
- No independent verification report or verdict has been written by apply; run `openspec-e13-verify-change` before archive.
