# Implementation Verification

- Change: simplify-crm-workspace
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-15T11:28:36+08:00
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice`
- Verified revision: `0fa1fbbfab2eb2cb3cb5c4b7abd00eeac5be03ef` with uncommitted repairs (17 modified inputs and one new Flutter source file)

## Summary

Independent verification passed. All eleven findings are verified resolved. MySQL confirmed that separate worksheets or customer-name column selections produce separate unnumbered records and that reimport with the same selection preserves both record IDs and versions. It also confirmed recovery of previously colliding records, rejection of an older pending preview before business writes, and single successful confirmation when matching previews are confirmed concurrently.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| Implementation and planning | One repo-local root at the recorded revision. OpenSpec returned `all_done` (15/15). |
| Acceptance criteria | Both delta specs, proposal, design and tasks under this change. |
| Implementation and checks | Backend CRM and task code, V51/V52 migrations, Flutter CRM routes and widgets, PC import and administrator console, test fixtures and project check documentation. |
| `verification-state.json` | SHA-256 `9382a5ef03903a4cb163c7b4d141cfbbf6ecee46f8dd6d752b59213fe3310dbc`, 3,941 files. |

Incremental post-sync review. Verified the previous state hash `4ba39e1947de02bdba7cbc560327c9d90b37763538b6752d08306cadf9bd826d` against the prior PASS. Only the two main specs changed. Both now contain exactly the applicable delta requirement changes, with the previous Purpose sections and unrelated requirements preserved. Strict change validation and validation of all four main specs passed. The controlling deltas, code, tests, configurations and dependencies are unchanged, so the independent backend, MySQL, Flutter, PC DOM and migration evidence still applies.

From the repo root, ran `python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture --root "$PWD" --output /tmp/simplify-crm-archive-synced.json` and repeated with `/tmp/simplify-crm-archive-reverified.json`. The script's `compare` command reported identical before and after review inputs. No custom exclusions. The inventory excludes ignored files and workflow files.

The MySQL checks used a disposable loopback instance and synthetic accounts. Browser and Android walkthroughs, real narrow-screen presentation and screen-reader checks remain unverified. This verdict uses the API, widget, DOM and static evidence in the coverage matrix. The prior upgrade fixture contained no populated task links, so link preservation on upgrade relies on migration inspection and separate live linked-task readback.

## Apply Handoff Review

`implementation-notes.md` identifies this change and the same project. Its Linux paths and dirty `a21e2f4` revision describe the original apply workspace. The present basis is the merged revision plus uncommitted repairs. The repair notes below are preserved as submitted, with independent dispositions added.

| Reminder | Disposition |
| --- | --- |
| Older chapter 2/3 checks use retired template APIs | Prior inspection still applies. The prior independent chapter 5 run passed 96 checks, including the repaired unnumbered rows and existing import branches. |
| API and widget evidence for PC, grants and Flutter | Prior independent live API, Flutter and DOM evidence applies to unchanged implementation. Interactive cross-device acceptance remains open. |
| Narrow screen and screen-reader checks | Prior Dart analysis and accessible conflict description DOM evidence apply. Actual device viewport and screen-reader behavior remain unverified. |
| Manifest 7 and explicit setup for older demo identities | Repeat manifest 7 setup passed again. The unchanged version guard and prior unseeded and legacy upgrade checks still apply. |
| Unrelated workspace and delivery artifacts | The snapshot delta contained only the current CRM repairs and their fixture changes. |
| No independent report at apply time | The previous independent report and matching snapshot are the baseline for this run. |

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec status --change simplify-crm-workspace --json` and `openspec instructions apply --change simplify-crm-workspace --json` | Complete | Repo-local `spec-driven` change with all required artifacts. |
| `openspec validate simplify-crm-workspace --type change --strict --json --no-interactive` | Pass | One valid change, zero issues. |
| `openspec validate --specs --json --no-interactive` and spec comparison | Pass | All four main specs valid. No remaining changes to sync in either capability. |
| `mvn -o -B -ntp test package` in `backend` | Prior pass reused | 304 tests, zero failures or errors, JAR packaged. |
| Flutter tests and `dart analyze` | Prior pass reused | 23 focused test passes. Previous full suite had 360 passes and 32 skips. No analyzer issues. |
| `git diff --check` and earlier `node --check crm-pc-import.js` | Pass | Current whitespace check and applicable prior PC script syntax check. |
| Node VM DOM probe for `crm-pc-import.js` | Prior pass reused | Unchanged script. Inline issue, accessible description, restored status and row-specific choice callback. |
| Fresh and legacy MySQL migration checks | Prior pass reused | Unchanged V51/V52. Fresh unseeded DB had no synthetic data. The upgrade preserved customer, contact, source, history, membership and batch data and checked company-scoped foreign keys. |
| `python3 backend/scripts/check_apply_crm_chapter5.py` against disposable MySQL 9.7.4 | Prior pass reused | 96 checks. Includes distinct worksheet rows, stable IDs and versions on reimport, legacy collision recovery and selected order number reimport. Ownership, permission and projection checks also passed. |
| Alternate source and fresh administrator import probes | Prior pass reused | Founder imported and updated an activity workbook with distinct headers. Ordinary employee was denied. A separate probe confirmed two numbered orders with the customer name in column four, real administrator audit, unchanged repeated import and preservation of independent profile values. The current script reruns the shared numbered import and reimport paths. |
| Additional disposable MySQL probes | Prior pass reused | Removed the mapping version marker from a pending unnumbered preview and observed HTTP 409 with zero detail writes. Confirmed two previews of the same workbook and mapping concurrently and observed one HTTP 200, one HTTP 409 and one persisted record. Selected two name columns in the same sheet and verified separate records and stable IDs and versions on both reimports. |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Customer follow-up logs / Review and append follow-ups | Widget test appends from the full timeline, checks success and reloads the latest entry. Chapter 5 confirms preview limit, real author and appended time. Separate storage verified by inspection. | V-004 resolved. Ordinary logs/comments isolation was not exercised in the same live sequence. |
| Customer follow-up logs / Enforce independent follow-up permissions | Chapter 5 confirmed create-only success and read denial. `CrmController` checks current permission before replay and exposes no follow-up edit/delete. | Update denial and exact cross-customer replay were inspected, with no new live run of those variants. |
| Localized and concise interface / Read fields and resolve a match without technical identifiers | Widgets cover source labels and real order numbers, localized grant fields and task assignee names. Prior Node DOM probe covers the inline, accessible PC choice. MySQL checks keep generated identifiers out of the source projection. | V-002 and V-009 resolved for presentation. |
| Independent Flutter workspace / Enter only the new workspace from Me | Chapter 5 confirmed founder, limited and no-grant sessions. Backend suite and Flutter route regression confirm retirement. Legacy report-only scope was inspected. | V-007 resolved. |
| Independent Flutter workspace / Invalidate a mounted workspace on revocation | Flutter widgets independently exercised a late main-detail response, late task success after partial revocation, timeline expiry during refresh and task-detail account change. The same keyed boundary wraps each secondary route. | V-001 resolved for the reported secondary-page issue. |
| Customer profiles / Review several sources and continue a follow-up | Widgets cover four sections, ordinal-only rows, order number and history detail, one task preview and pagination. The live API returns the order number according to its field grant, including older batches. | V-002 resolved. Full multi-contact sequence was not exercised on a device. |
| Customer profiles / Model a salon involving multiple companies | Chapter 5 sees only title and date for the scoped customer, then only title after revoking date from the same session. Founder history remains readable. | V-010 resolved. |
| Customer profiles / Choose business staff across teams | `CrmCustomerPage` pushes the ordinary task form with a prefilled customer, and `TaskFormPage` reuses the current assignee picker and publish path. Focused task guard tests passed. | Statically supported. Cross-team task creation via Flutter was not exercised live. |
| Membership eligibility / Review an annual pass and an outstanding service | Prior upgrade preserves fulfillment. Current Flutter numbered detail widget renders quota and fulfillment history. Existing date/quota/idempotency checks inspected. | History confirmed. Repeat, quota and out-of-window variants not rerun live. |
| Membership eligibility / View a partial membership summary imported from the store | Chapter 5 imported a partial summary and asserted no membership entitlement. Widget checks summary navigation. | Pass for the tested path. |
| Founder-managed permissions / See one field for seven days | Flutter tests in a different device zone verify UTC request, shown company times, date ordering, staged selection, name-plus-field request and expiry. Chapter 5 checks narrow grant readback and revokes in an existing session. | V-005 and V-006 resolved. |
| Founder-managed permissions / Deny delegation and stale replay | Guard suite and controller inspection confirm founder-only delegation and separate administrator role. Chapter 5 now exercises out-of-candidate denial. | Exact stale-write replay and direct administrator route matrix remain untested with live sessions. |
| Founder-managed permissions / Require read plus edit on the same field | `CrmPermissions` keeps field reads and rejects ordinary employee edits regardless of old writes. V51 leaves historical grant rows intact. | Statically supported. The live legacy fixture did not include this specific grant and write sequence. |
| Founder-managed permissions / Grant one customer without changing the organization role | Chapter 5 confirms scoped projections, and customer search uses name and authorized contact fields. Grant writes use the CRM grant table and audit trail. Ordinary task guards passed. | Supported for tested scope and code. No live before/after comparison of organization and work-log entitlements. |
| Founder-managed permissions / Do not combine a broad read scope with a narrow write grant | `CrmFollowUpService.requireCreate` checks create for the requested customer. Reads and writes use different action checks. | Statically supported. No explicit live two-customer sequence. |
| Synthetic demonstrations / Demonstrate different examples using the same workflow | Fresh unseeded upgrade and chapter 5 show isolated demo preparation, repeatability, completed task and author examples, and administrator mapped import. No commerce integration involved. | Supported by API and migration checks. Interactive cross-device walkthrough remains open. |
| Excel import / Update one source card without modifying another | Independent fourth-column administrator import creates two rows and audits the real administrator. Reimport leaves both rows and the independently maintained profile values intact. The current script repeats numbered import and reimport. | Pass. |
| Excel import / Resolve source data conflicts before writing | Chapter 5 confirmed exact-name and historical-alias choices and independently resolved and confirmed the offered order owner. Unresolved ownership cannot write. | V-008 resolved. |
| Excel import / Reject out-of-scope access and stale confirmations | Chapter 5 rejects changed exact-name candidates and stale ownership at resolution and confirmation. The employee import request was denied. Batch lookup predicates on organization and candidate reads remain company-scoped by inspection. Concurrent confirmation probe passed. | Pass with live and static evidence. Cross-company denial was inspected without a live second-organization run. |
| Excel import / Import a source with its own headers | Live founder import and reimport used a different worksheet, customer column and activity identifier and read back the updated record. | Pass for the tested activity source. |
| Excel import / Separate new records without a selected identifier | Live API imports and reimports the same unnumbered workbook with different sheet and name-column selections. Both independently persist, and both reimport paths keep contents, IDs and versions. Legacy fixture confirms the surviving record is reused and the earlier selection can be imported separately. | V-011 resolved. |
| Customer follow-up reporting / removal | MVC tests observed HTTP 404 for retired APIs. The widget tests confirm the removed CRM report path has no match and ordinary Statistics still matches. | V-007 resolved. |
| Optional customer link / Create and open the same task from CRM and the calendar | Existing task form remains the publish path. Chapter 5 matched the read-only detail to the current published version, and Flutter tests render its body and names. | V-003 resolved. Exact single-record route-to-calendar sequence remains untested live. |
| Optional customer link / Read a completed task through CRM while keeping ordinary task rules | Chapter 5 read completed tasks as a granted employee, and widgets verify pagination and late revocation. The ordinary task suite passed. | V-001 and V-003 resolved for their reported issues. Side-by-side live comparison through all ordinary entry points remains untested. |
| Optional customer link / Keep business execution independent of customer visibility | Widget test checks that an ordinary task loses its customer projection while its controls remain. The backend gates CRM task list and preview separately from profile view and ordinary task read. | Supported by focused checks and inspection. |
| Optional customer link / Preserve omitted fields and validate explicit changes | Existing `TaskService` handling preserves omitted links and validates changed links at publication or approval. Nearby guard/unit suite passed. | Statically supported. No live approval-time revocation sequence in this run. |

## Origin of Prior Findings

Git attribution uses the original implementation at `0fa1fbb`; it identifies where behavior first appeared or was exposed in the changed workflow.

| Prior findings | Commit evidence |
| --- | --- |
| V-001 through V-006, Flutter portion of V-009 | `rmy` added the task projection in `1eaeba1`, the affected Flutter detail, source, task and timeline screens in `5432a93`, and the grant workflow in `4423421`. |
| V-007, PC portion of V-009 | `hwj08` carried the already registered report route from `a6e020f` through the retirement work in `c7debf5`. The latter commit introduced the PC status mapping and conflict UI. |
| V-008 | `Excavator No.13` introduced the old resolution and confirmation checks in `e7f3dd0`. `hwj08` reused them for the PC mapping workflow in `c7debf5`. The independently observed owner-candidate rejection is in the uncommitted repair on this verification basis. |
| V-010 | `hwj08` added the founder-only history projection in `a6e020f`. `rmy` widened its condition to employees with any field read in `1eaeba1`, which exposed the missing field filter. |

## Findings

### V-001: Mounted secondary pages retain restricted CRM data

- Category: implementation
- Severity: high
- Requirement: Invalidate a mounted workspace on revocation. Task 4.4.
- Repair status: verified-resolved
- Repair notes: Bound secondary CRM views and follow-up compose to account, customer and effective grants in `crm_access_view.dart`, `crm_providers.dart`, `crm_task_pages.dart`, `crm_follow_up_page.dart` and `crm_customer_page.dart`. Flutter widget tests passed for late success after partial revocation, unrelated timeline access, expiry during an in-flight refresh and account changes. Task-list return refreshes authority.
- Reverification notes: The 23-test CRM run independently passed late task success after partial revocation, timeline expiry with a held summary request, and task-detail account switching. The shared permission view keys state by account and customer access, and the task return path invalidates the summary.

### V-002: Source views omit permitted summaries and history

- Category: implementation
- Severity: high
- Requirement: Customer profiles and generic business records. Both membership scenarios.
- Repair status: verified-resolved
- Repair notes: `CrmImportService.java` persists the selected workbook identifier as a source field. `CrmService.java` recovers identifiers for earlier confirmed PC imports from their workbook mapping, applies field grants, and excludes generated keys from the customer projection. The chapter 5 disposable MySQL checks passed for new and earlier imports, both grants, and an import without a record column. The 23-test Flutter CRM run passed, including the business number in detail and ordinal-only navigation. Earlier summary, membership and history coverage remains in the same suite.
- Reverification notes: The current MySQL run independently checks the real identifier and business label on new and historical imported records. An unrelated field grant does not reveal the number, the order-number grant does, and the no-identifier import keeps the generated identity out of the source projection. The Flutter widget showed only ordinal labels in the list and displayed the allowed number in detail, while a detail without that field omitted it.

### V-003: CRM task detail omits the body and exposes assignee IDs

- Category: implementation
- Severity: high
- Requirement: Optional customer link on existing tasks. Customer task filters and pagination. Localized interface.
- Repair status: verified-resolved
- Repair notes: Updated `CrmTaskQueryService.java` and `crm_task_pages.dart` for the published description, readable assignee names and server-driven pagination. The chapter 5 check matched the detail payload to the current published version, and widget tests reached the 201st completed task.
- Reverification notes: The MySQL check matched the task body and names to the published version. Flutter widgets displayed readable assignees and reached the 201st completed task. The ordinary task suite passed.

### V-004: The full follow-up timeline cannot append a log

- Category: implementation
- Severity: medium
- Requirement: Review and append follow-ups. Create-only success feedback.
- Repair status: verified-resolved
- Repair notes: Shared the scoped composer in `crm_follow_up_page.dart` and `crm_customer_page.dart`, with explicit successful-save feedback and refresh only where history is readable. Widget timeline append passed. The chapter 5 checks confirmed create-only success, read denial and correct author and time in an authorized projection.
- Reverification notes: Flutter append from the timeline passed with an updated newest row and success feedback. MySQL independently confirmed create-only success, read denial, and real author and timestamp on authorized readback.

### V-005: Custom grant times are rejected and use the device zone

- Category: implementation
- Severity: high
- Requirement: Founder-managed permissions. See one field for seven days.
- Repair status: verified-resolved
- Repair notes: Updated grant pickers and display in `crm_grants_page.dart` to use the company zone and submit UTC instants. Flutter widget checks under `TZ=America/Los_Angeles` passed for a seven-day grant, invalid date ordering and company-zone presentation.
- Reverification notes: Ran the Flutter grant picker test with TZ=America/Los_Angeles. It verified an explicit UTC start and end, seven-day validity, company-zone presentation and an invalid-range check.

### V-006: Grant navigation and selection miss required workflows

- Category: implementation
- Severity: medium
- Requirement: Founder-managed permissions. Design section on the employee picker, dates and paging.
- Repair status: verified-resolved
- Repair notes: Updated the workspace and router, grant steps in `crm_grants_page.dart`, CRM customer search and the transactional grant command. Widget tests passed for the staged picker, same-name customers, preserved selection, name-plus-field payload and mounted expiry. Disposable MySQL checks confirmed atomic grants and immediate revocation in the existing employee session.
- Reverification notes: Flutter tests passed the independent routes, staff/customer stage flow, preserved choices, readable matches, name-plus-field submission and mounted expiry. MySQL confirmed scoped grant readback and revocation in the existing session.

### V-007: The retired Flutter report route is still registered

- Category: implementation
- Severity: low
- Requirement: Independent Flutter customer workspace. Removal of customer follow-up reporting.
- Repair status: verified-resolved
- Repair notes: Removed `/business/stats` from `app_router.dart`. A route regression verified the retired path has no match and `/stats` still matches. The full Flutter suite also exercised ordinary Statistics navigation.
- Reverification notes: The Flutter router test found no /business/stats match and retained /stats. The existing backend retirement checks passed again.

### V-008: Import resolution and stale matching diverge at confirmation

- Category: implementation
- Severity: high
- Requirement: Resolve source data conflicts before writing. Reject out-of-scope access and stale confirmations. PC import design.
- Repair status: verified-resolved
- Repair notes: `CrmImportService.java` accepts a row's offered owner, verifies the ownership snapshot before resolution and confirmation, and updates the existing detail in the original transaction. The 70-check chapter 5 disposable MySQL run passed for unchanged and stale owner selections, existing ownership, zero writes on stale confirmation, alias choices, and unrelated-candidate denial. A Node DOM fixture drove the actual PC row control against the live loopback endpoint and observed HTTP 200 for current selections and HTTP 409 for a changed order. The full Maven run passed 304 tests. Pending previews for existing orders that predate the ownership snapshot require a new preview.
- Reverification notes: The current MySQL run independently verifies that the offered owner resolves successfully and confirmation updates the same detail and customer. Unresolved and stale imports leave business data unchanged. Choosing an unrelated customer is rejected, and both eligible alias choices still confirm. The prior independent DOM probe establishes that the unchanged PC control submits the issue row and selected candidate.

### V-009: Some statuses and field labels display internal values

- Category: implementation
- Severity: medium
- Requirement: Localized and concise customer workspace interface.
- Repair status: verified-resolved
- Repair notes: Updated custom-field labels, legacy status labels and inline import decisions in `crm_grants_page.dart`, `crm_labels.dart`, `crm_source_pages.dart` and `crm-pc-import.js`. Widget, Node rendering and syntax checks passed. The chapter 5 check confirmed the restore preview action. Interactive browser and screen-reader testing remain unverified.
- Reverification notes: Flutter checks passed for custom column labels and legacy status. The prior independent Node DOM probe verified restored status, accessible inline text and row-specific callback with a readable candidate. V-008 now confirms the selection is accepted by the live API. Full browser and screen-reader walkthroughs remain open.

### V-010: Legacy source history bypasses the field projection

- Category: implementation
- Severity: medium
- Requirement: Model a salon involving multiple companies. Legacy field reads retain their granted scope.
- Repair status: verified-resolved
- Repair notes: Applied legacy title, date and status grants in `CrmService.java` and preserved founder contribution history. Chapter 5 verified both the founder history and a shared salon projection with only title and date, then confirmed field removal after revocation. The Flutter source view renders the resulting field projection.
- Reverification notes: The rerun of chapter 5 confirmed a shared salon yielded only title and date in a scoped employee session, then only title after date revocation. Founder read kept contribution history.

### V-011: Unnumbered records on different workbook sheets overwrite one another

- Category: implementation
- Severity: high
- Requirement: Excel import by information source. New content without a record identifier forms a separate item. Reimport with the same file and configuration does not duplicate rows.
- Repair status: verified-resolved
- Repair notes: `CrmImportService.java` keys unnumbered rows by workbook hash, selected sheet, customer-name column and original row number within the source. Earlier generated keys are reused through confirmed batch provenance. Where several selections shared one old key, the latest confirmed selection retains the surviving record and reimporting an earlier selection creates its own record. Pending unnumbered previews created before this repair require a fresh preview. The chapter 5 script reproduced the overwrite before the repair, then passed 96 checks on disposable MySQL, including both sheet values, unchanged detail IDs and versions on reimport, legacy collision recovery and selected order-number reimport. Maven passed 304 tests and packaging succeeded.
- Reverification notes: The two-sheet API fixture confirmed one separate record per sheet and unchanged reimport of both, with stable identifiers, versions and contents. The legacy fixture reconstructed the old collision and independently verified that the earlier selection can be recovered without rewriting the surviving latest record. Additional probes passed for pending-pre-repair preview rejection without writes, concurrent confirmation and distinct name-column selections. Explicit order number reimport still reaches the existing record.
