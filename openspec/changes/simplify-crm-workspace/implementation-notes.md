# Implementation Notes

- Change: `simplify-crm-workspace`
- Schema: `spec-driven`
- Store: local
- Implementation root: `C:\Users\20943\Desktop\software_test_practice`
- Updated: 2026-12-13 22:22 Asia/Shanghai
- Base revision: `12106b05`; chapters 1 and 2 are delivered on branch `hwj`. Unrelated untracked files predate this work.
- Progress: 6/15 tasks complete; chapters 1 and 2 completed, stopped at requested chapter boundary

## Implementation Map

| Task / requirement | Code and tests | Decisions / context |
| --- | --- | --- |
| 1.1 profile source, remarks, company source, follow-up storage | `backend/src/main/resources/db/migration/V51__crm_profile_sources_followups_and_import_actors.sql`; `backend/src/main/java/cn/pandora/crm/CrmService.java`, `CrmTemplateService.java`; `backend/src/main/java/cn/pandora/seed/DemoSeed.java` | `service_need` stays independent. Existing source definitions and headers remain; company/source pairs are backfilled and enforced for cards, memberships, batches and aliases. Templates and demo preparation also create company/source pairs. `display_label` starts from the existing header. Existing customer and task IDs are unchanged. |
| 1.2 import actor foreign keys and audit labels | V51 migration; `backend/src/main/java/cn/pandora/crm/CrmImportService.java` | Import path customer, card, detail, batch and alias actor columns now reference company-scoped principals. Batch reads resolve both employee and admin display names. Admin PC route is task 2.2, not added here. |
| 1.3 permissions and follow-up API | `CrmPermissions.java`, `CrmService.java`, `CrmFollowUpService.java`, `CrmController.java`, `backend/src/test/java/cn/pandora/crm/CrmChapterOnePermissionsTest.java` | Old write/report grants remain stored for audit but no longer authorize employees. Founder retains maintenance. `follow_up` read/create are separate. Follow-up creation returns only success; list requires read. Existing `task_link/read` still passes through ordinary task visibility in `CrmTaskQueryService.linkedTasks`, so it does not enable full CRM task reads. Full CRM task projection belongs to task 3.3. |
| 2.1 PC workbook mapping, preview and confirm | `V52__crm_pc_import_mapping.sql`, `CrmCatalog.java`, `CrmImportService.java`, `crm-pc-import.js` | Workbook sheet, name column, optional record column, source and Chinese labels are persisted with each batch. Existing matching and transaction revalidation remain. Without a record column, file hash plus original row number provides stable reimport identity. New source fields become available to later CRM reads. Ambiguous historical source names require explicit source selection. |
| 2.2 PC roles and audit | `admin.html`, `crm-pc-import.js`, `CrmImportController.java`, `CrmPermissions.java`, `CrmImportRouteBoundaryTest.java` | Administrator uses `/api/v1/admin/crm/imports`; fixed founder uses `/api/v1/crm/pc-imports`. Both reach the same service. Administrator batch listing and reads are limited to their own batches. Customer writes, confirmations and audit use the actual account principal. Ordinary employees cannot import; administrator CRM business and grant routes remain blocked. |
| 2.3 old entry retirement | `flutter/lib/core/router/app_router.dart`, `flutter/lib/features/crm/crm_workspace_page.dart`, removed Flutter import/template pages, `CrmController.java`, `CrmImportController.java`, `CrmRemovedRoutesTest.java`, `flutter/test/features/crm_workspace_test.dart` | Old Flutter import, template and report routes and buttons are removed; old import, template and report APIs return 404. Stored batches, source data and independent business statistics remain. Customer list search stays in its existing route. |

## Checks Run

| Command / check | Working directory / setup | Result | Run time |
| --- | --- | --- | --- |
| `mvn -q test` | `backend`, no DB required | Pass; 43 Surefire reports, no failures or errors | 2026-12-13 |
| `java -cp ... scripts/Migrate.java` | `backend`, isolated MySQL 9.7 `crm_ch1_empty` | 51 migrations applied through V51 | 2026-12-13 |
| `java -cp ... scripts/Migrate.java 50` then V51 | `backend`, isolated `crm_ch1_upgrade` fixture with employee customer, contact, source card and batch | Upgrade succeeded; old customer `service_need` preserved; contact count 1, cards 1→2 after admin fixture, batches 1→2; admin creator/confirmer/alias/detail writes accepted | 2026-12-13 |
| V50 task-link fixture then V51 | isolated `crm_ch1_link` | Linked `task_versions.customer_id` count remained 1 | 2026-12-13 |
| Cross-company source insert | isolated `crm_ch1_upgrade` | Rejected by `fk_crm_card_company_source` | 2026-12-13 |
| `.runtime/CrmPermissionProbe.java` | isolated `crm_ch1_upgrade` | Partial field read, independent follow-up read/create, old write/report denial, expiry, cross-customer denial passed | 2026-12-13 |
| `.runtime/CrmReplayProbe.java` | isolated `crm_ch1_upgrade` | After revocation, cached idempotent replay returned 403; only first follow-up row inserted | 2026-12-13 |
| `git diff --check` | repository | Pass | 2026-12-13 |
| `mvn -q test` | `backend`, no DB required | Pass; 303 tests, 0 failures/errors | 2026-12-13 |
| `java -cp ... scripts/Migrate.java` | isolated MySQL 9.7 `crm_ch2_fresh` | Fresh V1–V52 migration passed | 2026-12-13 |
| `.runtime/CrmChapterTwoProbe.java`, `CrmNewSourceProbe.java`, `CrmConflictProbe.java`, `CrmRaceProbe.java`, `CrmActorsProbe.java` | isolated MySQL service fixtures | Fourth-column name, another source, no-record and record-key reimport, Chinese labels, conflicts, expiry, stale data, parallel confirmation, cross-company scope, admin/founder actor audit passed | 2026-12-13 |
| `flutter analyze ...`, `flutter test test/features/crm_workspace_test.dart` | `flutter` | Analyze clean; 10 widget tests passed | 2026-12-13 |
| `node --check crm-pc-import.js`, `git diff --check` | repository | Pass | 2026-12-13 |

## Verification Reminders

- Recheck V51 against a production-like MySQL version and a richer historical dataset; isolated fixtures covered the key foreign keys and preservation paths but not every legacy record type.
- Test the PC import UI in a browser with real account sessions during cross-end acceptance (task 5.1). Service, route and widget checks cover the main behaviors, but a browser interaction check has not yet been run.
- Task 3.3 must consume `customer_task/read` for the new full read-only task route. Old `task_link/read` keeps its ordinary-task visibility filter.
- Task 3.4 adds the Flutter follow-up UI and preview; chapter 1 provides storage, permissions, pagination and the API only.
- The isolated MySQL process was shut down after verification. Its ignored data directory `backend/.runtime/crm-ch1-mysql` remains because automatic command approval rejected recursive deletion; this does not affect the project database.
