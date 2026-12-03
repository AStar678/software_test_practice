# Implementation Notes

- Change: add-customer-business-and-hr-workspaces
- Schema: spec-driven
- Store: local
- Implementation roots: `/home/rmy/桌面/panDuola` (backend, Flutter, root Web)
- Updated: 2026-12-01T11:21:14+08:00
- Implementation revision: `f7820f1`; dirty worktree includes this change, `admin.html`, and the pre-existing unrelated `flutter/.vscode/launch.json`
- Progress: 17/17 tasks complete; ready for independent verification.

## Prerequisite Evidence (Task 1.1)

- Archived prerequisite: `openspec/changes/archive/2026-11-30-refine-task-workflows-and-employee-validation/verification.md`.
- Archived verdict: PASS, verified at `2026-11-30T19:43:47+08:00`, verified revision `6ba2638`, dirty worktree; all findings closed.
- Current branch contains the prerequisite merge: HEAD `f7820f1` is the PR #63 merge whose parent line includes `4bcb127 finish refine-task-workflows-and-employee-validation` and `6ba2638 Merge pull request #62`.
- Baseline code checks:
  - `flutter/lib/features/tasks/presentation/task_table_page.dart:751` renders assignees from `task.assigneeIds` in order.
  - `backend/src/main/java/cn/pandora/admin/EmployeeProfileFields.java:29` uses `codePointCount`.
  - `backend/src/main/resources/db/migration/V39__employee_identity_documents.sql` and `V40__task_version_author_principal.sql` are present.
  - Existing migrations ended at V40 before this change; V41/V42 are append-only.

## Implementation Map

| Task / requirement / scenario | Code and tests | Decisions / context |
| ----------------------------- | -------------- | ------------------- |
| 1.2 append-only customer/HR schema | `backend/src/main/resources/db/migration/V41__customer_business_workspace.sql`, `V42__hr_workspace.sql`; isolated empty-schema run | New tables start empty; no inserts or grants on upgrade. Existing migrations and business tables were not edited. |
| 2.1 permission summary, founder grants, audit, replay authorization | `BusinessPermissions.java`, `BusinessController.java`, `ModuleWrites.java`; acceptance script permission/revocation cases | Permissions are per functional action and bound to all/selected customers. Domain version fences idempotent replay without advancing the old task `authzVersion`. |
| 2.2 customer profiles, company contacts, scoped query/write | `BusinessService.java`, `BusinessController.java`; acceptance script customer/contact/idempotency cases | Selected readers see only scoped customer rows; business-only writers get redacted summaries and no contacts/memberships. |
| 2.3 generic business records and multi-customer links | `BusinessService.java`, `V41`; acceptance script multi-customer/association/candidate cases | Customer associations are checked as full old and new sets. Candidate projection contains only employee summary fields. |
| 2.4 memberships and two fulfillment modes | `BusinessService.java`, `V41`; acceptance script quota/completion/overage/future-date/idempotency cases | Quota updates lock the benefit row and reject overage. Completion is one-way. Actual occurrence date must be inside the membership and not after company today. |
| 2.5 frozen contribution roster and employee stats | `BusinessService.java` contribution/stats methods; acceptance script stats/paging/no-customer-data cases | Contributions are created only when a record becomes `happened`; pending/cancelled records do not count. Stats return only type, date and role. |
| 3.1 Flutter Me entry, routes, refresh and guards | `flutter/lib/features/shell/destination_pages.dart`, `flutter/lib/core/router/app_router.dart`, `business_providers.dart`; `flutter/test/features/business_workspace_test.dart` | The sole Me tile is server-authority driven. Direct unsupported views are refused. The existing five bottom destinations and company calendar routes were not changed. |
| 3.2 Flutter customer/contact/membership UI | `flutter/lib/features/business/presentation/business_pages.dart`, `flutter/lib/features/business/data/business_api.dart`; widget tests | Read-only grants hide write controls; write grants expose customer/contact/membership/fulfillment actions. Customer detail renders remaining quota and open/complete service state. |
| 3.3 Flutter business records, stats and founder grants | `business_pages.dart`, `business_api.dart`; widget tests and acceptance script | Business form supports multiple customers and owner/participant separation. Stats never link to business details. Grant page is reachable only for the founder capability. |
| 4.1 admin HR grant/revoke and HR-purpose PC session | `AuthService.java`, `AuthFilter.java`, `Actor.java`, `HrAccessService.java`, `HrAdminController.java`; acceptance script and HR browser check | Employee login accepts optional `purpose=hr`; sessions store the purpose. HR sessions can reach only `/hr` and `/auth`; ordinary app sessions cannot reach `/hr`; admins cannot read HR data. |
| 4.2 HR employee files and duties | `HrService.java`, `HrController.java`; acceptance script file/duty/version cases | HR reads name, current organization, hire date, status and supplementary duties only; phone, email and identity number are not projected. |
| 4.3 contracts, renewals and private PDFs | `HrService.java`, `HrController.java`, `V42`; acceptance script upload/download/invalid-file/renewal/stale-version cases | PDF bytes are private DB content, never in a normal DTO or audit. Contract/attachment writes use module version + idempotency; upload checks actual PDF magic and 10 MiB bound. |
| 4.4 company-date expiry list | `HrService.expiring`; acceptance script 29/30-day and renewal-chain cases | Warning window is inclusive and configurable; open-ended, not-yet-effective and inactive-employee contracts are excluded. Only explicitly linked renewals suppress the prior contract. |
| 4.5 PC login split and HR UI | `admin.html`; `check_apply_customer_business_hr_browser.py` / `.js` | Same login form selects admin vs employee HR without fallback. Admin gets only the HR-access tab. HR loads no admin data and cannot see the customer workspace. |
| 5.1 synthetic demo preparation | `backend/src/main/java/cn/pandora/seed/DemoSeed.java`, `backend/scripts/prepare_demo.py` | Demo adds three customers, memberships, four generic business records, differentiated grants, HR profiles, five contracts and two PDFs. Normal startup and repeat preparation do not add these rows. |
| 5.2 end-to-end and regression | `backend/scripts/check_apply_customer_business_and_hr.py`; existing regression scripts listed below | Isolated demo DB and packaged service, never the normal database. |

## Checks Run

| Command | Working directory / setup | Result / evidence | Run time or revision |
| ------- | ------------------------- | ----------------- | -------------------- |
| `mvn -o -B -ntp test` | `backend/` | 259 tests, 0 failures/errors/skips | 2026-12-01 |
| `flutter test --no-pub --reporter compact` | `flutter/` | 309 passed, 32 skipped real-backend cases, 0 failed | 2026-12-01 |
| `dart analyze` | `flutter/` | No issues found | 2026-12-01 |
| `python3 scripts/check_apply_customer_business_and_hr.py` | `backend/`; isolated demo DB and packaged JAR | 62/62 PASS; report `audit/add-customer-business-and-hr-workspaces/integration.json` | 2026-12-01 |
| `python3 scripts/check_apply_customer_business_hr_browser.py` | `backend/`; real Chrome; disposable fixture | 18/18 PASS; report `audit/add-customer-business-and-hr-workspaces/hr-browser.json` | 2026-12-01 |
| Isolated empty-schema migration start | scratch MySQL DB, packaged JAR, seed disabled | 42 successful migrations; new customer/HR tables and old core tables all had 0 rows; scratch DB dropped | 2026-12-01 |
| `python3 scripts/check_apply_offboarding.py` | `backend/`; disposable fixture | 108/108 PASS; existing offboarding and identity-search regressions remain green | 2026-12-01 |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_admin_lifecycle_browser.py` | `backend/`; real Chrome | 41/41 PASS; admin lifecycle console remains green | 2026-12-01 |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_refine_task_workflows.py` | `backend/`; real Chrome + isolated DB | 105/105 PASS in report; prerequisite task/detail/history regressions remain green | 2026-12-01 |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_admin_login_phone.py` | `backend/`; real Chrome + isolated DB | 18/18 PASS; admin login-phone projection remains green | 2026-12-01 |
| `python3 backend/scripts/check_web_resources.py --repo . --jar backend/target/pandora-backend-0.1.0.jar` | repo root | 15/15 PASS; packaged `admin.html` and static resources are byte-identical to sources | 2026-12-01 |
| `openspec validate add-customer-business-and-hr-workspaces --strict --json` | repo root | PASS, 0 issues | 2026-12-01 |
| `openspec validate --specs --strict --json` | repo root | 2/2 PASS; only pre-existing long-requirement INFO notices | 2026-12-01 |
| `git diff --check` | repo root | no whitespace errors | 2026-12-01 |
| `flutter test --no-pub --reporter compact` (latest full run after final edits) | `flutter/` | 309 passed, 32 skipped, 0 failed | 2026-12-01T11:21 |
| `mvn -o -B -ntp test` (latest full run after final edits) | `backend/` | 259 passed, 0 failed | 2026-12-01T11:21 |

Browser commands need `CHROME_BIN=/usr/bin/google-chrome` on this Linux host because the shared fixture defaults to a macOS Chrome path. An initial attempt without that environment variable failed only at process spawn and was rerun successfully with the explicit path. The HR browser runner sets this default itself.

## Verification Reminders

- The acceptance script is API/database evidence; Flutter widget tests cover entry authority, direct-route refusal, read/write control visibility, quota display and completion display, but they do not drive every new form through a real backend.
- Quota concurrency is protected by an `InnoDB` row lock plus idempotency; the acceptance script proves repeated-key non-double-count and overage rejection, not a high-concurrency stampede.
- Cross-company isolation is enforced by company-keyed foreign keys and scoped queries; the acceptance script proves admin/ordinary-app/HR route separation and scoped object denial, not a second populated company through the UI.
- The expiry checks compute dates from the current Asia/Shanghai company date. A verifier running near midnight should treat the dynamic dates as intentional.
- Inactive/former employee contracts are excluded from reminders by query; the automated demo does not seed an inactive employee contract.
- The synthetic demo uses `prepare_demo.py`, not normal startup. `audit/add-customer-business-and-hr-workspaces/` is generated evidence; tracked audit files from earlier changes were restored before this handoff.
- `flutter/.vscode/launch.json` was dirty before this change and is unrelated. The untracked `.vscode/` directory was also pre-existing and untouched.
- This is apply evidence only; no independent verification verdict has been set.
