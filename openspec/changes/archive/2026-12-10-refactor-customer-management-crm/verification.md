# Implementation Verification

- Change: refactor-customer-management-crm
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-10T18:13:14+08:00
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice`
- Verified revision: `9b629d9925c3f973c0a5fce39e9b9a00a9253428` plus 20 modified inputs recorded in the snapshot

## Summary

V-007 passed independent re-verification. Returning to the foreground requests fresh report rows and totals with the existing owner and overdue filters. Routine permission polling still preserves any pending page. All seven findings are verified-resolved.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| Repo-local planning | OpenSpec reported all four artifacts complete and 15/15 tasks checked. Reviewed the proposal, design, tasks and both delta specs. |
| Implementation and planning root | One shared project root. Reviewed the backend, Flutter and Web entry points. CRM implementation commits `e7f3dd0` and `a6e020f` are present at the verified merge. |
| `verification-state.json` | SHA-256 `5dd95ec4d33a7d31c740c50870cdb9b3cc0cd05b19533bb8c47e8261ce040ac2`, 3,889 files. |

Incremental re-verification. The saved state matched the prior report's SHA-256, `b124175ba6f6edfbe261618cde84e90a082f24cd3638747bd1e2b72ac152aabb`. The comparison exited 1 with two modified files, `flutter/lib/features/crm/crm_workspace_page.dart` and `flutter/test/features/crm_workspace_test.dart`. The full Flutter regression suite, targeted analysis, strict validation and both earlier independent report probes were rerun. The unchanged backend, migration, dependency and planning inputs preserve earlier independent Maven, live CRM and upgrade evidence.

Capture before and after used `python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture --root /Users/watuji/MyGitDev/software_test_practice --output <snapshot.json>`. Compare used the same script with `compare <before.json> <after.json>` and exited 0 with identical inputs. No explicit exclusions were added. The script's standard workflow-file exclusions and Git ignore rules applied.

Flutter skipped 32 live-demo tests that require a separate service on port 8080. Native-device interactions and an integrated Flutter-to-live-CRM flow were outside this run. Prior backend integration evidence used a disposable local MySQL instance.

## Apply Handoff Review

`implementation-notes.md` identifies the selected change and repository. Its Windows paths and dirty pre-merge revision are historical. The implementation map matches the two committed implementation changes, and current checks used the Mac checkout. The strict-validation warning in the handoff did not recur under the prescribed command. The handoff's logs and committed integration JSON were not counted as evidence.

| Reminder | Disposition |
| --- | --- |
| Fresh demo and older upgrade | Chapters 1 and 5 independently passed the empty, V42 upgrade and explicit manifest 5 paths, including repeat preparation. |
| Membership source heuristic and summary-only Excel input | V43 backfill and chapter 1 exercised annual pass and service classification. Chapters 3 and 5 verified the distinction between partial Excel summaries and seeded structured memberships. Source reassignment is outside the stated scope. |
| Minimal writes and post-save readback | Chapter 1 exercised minimal responses and replay after revocation. Flutter profile saves call `load()` again. The import widget test independently verified durable readback (V-003 resolved). |
| Collection read | `CrmPermissions.readableFields` and the grant screen treat an explicit whole-record read as all fields in that category or source. Collection adds and removes remain separate from field writes. Chapter 1 exercised field and collection behavior. |
| Shared template catalog | Confirmed from V43 and `CrmTemplateService.save`. Template definitions are product-wide, and the planning artifacts do not expressly define per-company template ownership. Customer, grant and import row scope remain company-specific. |
| Retired API and legacy history | Chapter 5 got 410 on old read, write and candidate routes and read contribution history through CRM. Controller mapping and filter inspection found the legacy controller under the retired prefix. V43 exposes backfilled fields to authorized staff and keeps full legacy contributions founder-only. |
| Approval loss and task history | Chapter 2 verified that lost applicant authorization leaves the proposal pending with no partial publication and that administrator history omits customer data. The employee API does not expose complete task history. |
| Notification and log projections | Chapter 2 exercised both authorized and unauthorized readers. `WorkspaceService` resolves the currently published link when reading notification and log views. |
| Task-link replay version and import write version | Chapter 2 passed linked cache invalidation on revocation and ordinary replay. An actual V42-to-V45 upgrade confirmed ordinary replay. Import confirmation increments the separate CRM write version. |
| Separate task-link actions | Chapter 2 verified clear, replace and the clear capability without a customer projection. Flutter submitted explicit null in that case (V-005 resolved). |
| Report query cost and UI row limit | Chapter 2 verified totals, projection and pagination. Flutter retained a pending later page during an unchanged authority poll (V-004 resolved). Throughput at scale was outside this run. |
| Tombstoned keys | The import apply plan supports restoration. `CrmService.createDetail` independently rejects an occupied key, including a tombstone. The artifacts do not require manual restoration. |
| Founder-only import | Chapter 3 rejected ordinary employee preview, confirmation, batch and template requests. Flutter's direct import and template routes use the founder flag. |
| Store activity date | No import-derived `last_activity_date` is required. Chapter 3 and the Flutter widget tests verified the collapsed order status and order placement presentation (V-002 resolved). |
| Preview retention | Chapter 3 verified expired confirmation fails without customer writes. The implementation keeps the batch for audit. A retention or discard policy is outside the artifacts. |
| Header semantics | Chapter 3 verified second-column enforcement, missing and duplicate header locations and preservation behavior. The spec requires recognition of all 20 store fields. It does not require every optional field to be present in each file. |
| Parser limits and formats | The four parser tests and chapter 3 exercised value-only parsing, dates, amounts and formatted identifiers. `CrmExcelReader` bounds workbook size and uses cached formula results. |
| Audit, current grants and clock | Chapters 1 and 3 exercised audit writes, effective and expiry behavior on existing sessions, and stale import previews. |
| Flutter authority refresh | Current widget tests passed for expiry, late responses, mounted task details, import polling, report foreground reload and pagination during ordinary permission polling. |
| Older all-in-one demo check | Used the four CRM runners and the Flutter regression suite. The broader legacy browser smoke script was outside the checks selected for this change. |

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec status --change refactor-customer-management-crm --json` and `openspec instructions apply --change refactor-customer-management-crm --json` | PASS | Local repo, `spec-driven`, all planning artifacts present. |
| `openspec validate refactor-customer-management-crm --type change --strict --json --no-interactive` | PASS | One valid change, zero issues. |
| `mvn -o -B -ntp test package` from `backend/` | PASS, reused | 264 tests and a successful package. |
| `python3 scripts/check_apply_crm_chapter1.py` | PASS, reused | 275 checks for migration, permissions and CRM data. |
| `python3 scripts/check_apply_crm_chapter2.py` | PASS, reused | 143 live assertions for task lifecycle, projections, reporting, authorized clear and replay. |
| `python3 scripts/check_apply_crm_chapter3.py` | PASS, reused | 126 checks for imports, conflict handling and storefront projections. |
| `python3 scripts/check_apply_crm_chapter5.py` | PASS, reused | 19 checks for demo setup, live permissions and legacy retirement. |
| Independent historical replay from `58bd3a4` through V45 | PASS, reused | A V42 task submission replayed after migration with the same session, key and payload. The HTTP 201 response matched and one task version remained. |
| `flutter test --no-pub test/features/crm_workspace_test.dart <prior-foreground-probe.dart> <prior-polling-probe.dart> --reporter expanded` | PASS | 13 widget tests, including both prior independent probes. The new project test checked both filters, hiding stale rows while loading and rendering refreshed rows and totals. |
| `flutter analyze --no-pub lib/features/crm/crm_workspace_page.dart test/features/crm_workspace_test.dart` | PASS | No issues. |
| `flutter test --no-pub --reporter expanded` from `flutter/` | PASS with skips | 335 passed and 32 live-demo skips. |
| `git diff --check` | PASS | No whitespace errors. |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Independent Flutter workspace / Enter only the new workspace from Me | `destination_pages.dart`, `app_router.dart` and `crm_workspace_page.dart` gate the new entry and sections. The report-only widget test and chapter 1 prove the independent report scope. Web entry point inspection found no CRM entry. | Supported. |
| Independent Flutter workspace / Invalidate a mounted workspace on revocation | Chapter 1 and the widget tests independently checked last-grant and partial expiry, a late detail response, an open order drill-down and a mounted task with an unchanged task workflow. | Supported, V-001 resolved. |
| Independent Flutter workspace / Foreground revalidation (requirement text) | Independent lifecycle probe observed both a fresh summary and a fresh report request. The project widget case verified stale rows disappear pending the new response. | Supported, V-007 resolved. |
| Customer profiles and generic records / Review several sources and continue a follow-up | Chapters 1, 2 and 5 exercised profile/contact, distinct source cards, memberships, legacy activity and same-ID tasks. Chapter 3 checked storefront order placement and projection. Widget tests rendered the summary and drill-down. | Supported, V-002 resolved. |
| Customer profiles and generic records / Model a salon involving multiple companies | Chapter 1 exercised the shared salon projection and scoped search. `CrmService.projectSources` scopes every card read to company and customer, and includes only readable values. `_SourceCard` has no other-customer action. | Supported. |
| Customer profiles and generic records / Choose business staff across teams | The customer entry routes to the existing task form. Source inspection confirms it reuses the existing assignee loading, search and save flow. Chapter 2 exercises publication with multiple assignees and a single task ID. | Existing path supported. A combined Flutter customer-prefill and cross-team selection interaction was not independently run. |
| Membership eligibility / Review an annual pass and an outstanding service | Chapter 1 exercised company dates, valid dates and quota, fulfillment result and history, repeat submission, expiry rejection and history preservation. | Supported. |
| Membership eligibility / View a partial membership summary imported from the store | Chapter 3 imported synthetic partial summary rows and checked that structured membership data was not created. | Supported. |
| Founder-managed scopes / See one field for seven days | Chapter 1 ran a short real expiry and exercised list and detail with name and paid amount. Chapter 5 verified expiry metadata and projected orders. The partial-expiry widget test checked an open drill-down. | Supported. |
| Founder-managed scopes / Require read plus edit on the same field | Chapter 1 exercised update-only rejection, same-field read and edit, initial value creation, clearing and collection authorization. | Supported at the API. |
| Founder-managed scopes / Deny delegation and stale replay | Chapter 1 verified founder-only operations, cross-company scoping, grant audit and replay after revocation. Chapter 2 verified denied linked replay after grant removal. The independent upgrade probe retained ordinary replay. | Supported, V-006 resolved. |
| Founder-managed scopes / Grant one customer without changing organization role | Chapter 1 checked scoped reads, search and denied writes. Chapter 2 checked task access independently of CRM and log/task projections. | Supported on new requests. |
| Founder-managed scopes / Do not combine broad read with narrow write | `CrmPermissions.requireFieldWrite` calls the read and update predicates independently. The write predicate matches only a grant for the requested customer or an explicit company-wide write grant. Chapter 1 covers scoped writes and live read dependency. | Supported by source and adjacent assertions. |
| Synthetic demos / Demonstrate different examples using the same workflow | Chapter 1 showed zero CRM seed data on ordinary empty startup and verified V42 data preservation. Chapter 5 prepared manifest 5 twice and read orders, annual passes, activity, task and expiry data. Chapter 3 used only generated Excel. | Supported through local API and database checks. |
| Follow-up reporting / Find overdue follow-ups without expanding access | Chapter 2 verified owner filtering, deduplication, overdue counts and pagination. Flutter kept report filters and reconciled later rows after a delayed summary poll. Foreground return reloaded the filtered report and rendered the refreshed rows and totals. | Supported, V-004 and V-007 resolved. |
| Follow-up reporting / Keep report-only access separate | Chapter 2 saw zero details and counts for report-only access. Chapter 1 denied direct customer detail. The report-only Flutter widget opened the report with no customer-list request. | Supported. |
| Excel import / Update one source card without modifying another | Chapter 3 checked same-name rows, two orders, repeat import, blank preservation and retained manual and annual-pass values. Flutter showed an order diff and confirmed batch readback. | Supported, V-003 resolved. |
| Excel import / Resolve source data conflicts before writing | Chapter 3 checked ambiguity, resolution, original rows, field conflicts, stale previews and atomic refusal. Flutter showed a header error, before/after fields and proposed customer type after resolution. | Supported. |
| Excel import / Import a source with its own headers | Chapter 3 checked a custom activity template, worksheet selection, keyed details, updates and unchanged repeat import. Flutter kept its preview across a routine refresh and cleared it on founder access loss. | Supported. |
| Optional task link / Create and open the same task from CRM and calendar | Chapter 2 verified one published task ID on the task and customer routes. Static inspection traced CRM prefill and detail links into the existing task form and detail routes. | Backend supported. The full calendar-to-CRM Flutter navigation was not run on a native device. |
| Optional task link / Keep business execution independent of visibility | Chapter 2 verified ordinary task operation without CRM projection and gated reporting, approval, notification, history and work-log reads. The Flutter widget retained task controls while removing the mounted customer projection. | Supported. |
| Optional task link / Preserve omitted fields and validate explicit changes | Chapter 2 verified omission, pending isolation, replacement, clear without link-read permission and atomic approval recheck. Flutter submitted an explicit null for an unprojected link. Prior V42-to-V45 replay remains applicable. | Supported, V-005 and V-006 resolved. |
| Proposal, design and tasks / Old business retirement, historical data, regular navigation and task flow | V43–V45 retain IDs/history. Chapters 1 and 5 verified migration and retirement, and Flutter regression covered existing destinations and task screens. | Supported on the tested paths. |

## Findings

### V-001: Mounted Flutter views retain customer data past access changes

- Category: implementation
- Severity: high
- Requirement: Independent Flutter workspace, “Invalidate a mounted workspace on revocation,” and Optional customer link on existing tasks
- Evidence: [crm_customer_page.dart](../../../flutter/lib/features/crm/crm_customer_page.dart#L48), [order dialog](../../../flutter/lib/features/crm/crm_customer_page.dart#L204), [task_detail_page.dart](../../../flutter/lib/features/tasks/presentation/task_detail_page.dart#L99), [task_providers.dart](../../../flutter/lib/features/tasks/presentation/task_providers.dart#L27).
- Expected: Customer data and actions clear at the applicable expiry or when refreshed authorization removes access. Open drill-downs and task detail projections follow the same authority.
- Actual: The CRM detail expiry timer refreshes only the summary. When another CRM grant keeps the entry visible, the existing detail payload can render again until its separate five-second detail fetch. The order dialog captures fields outside the authority-aware widget. Task detail renders the cached customer link and its provider observes account epoch but no CRM grant refresh. The existing late-response widget test covers a denied module entry.
- Repair guidance: Bind the customer projection and its overlays to current CRM authority and reject late detail results from superseded authorization. Preserve the task screen and its ordinary controls when the link projection disappears.
- Acceptance checks: Add widget coverage for partial expiry, an open customer drill-down, a stale detail response and an open task with a removed customer-link projection.
- Repair status: verified-resolved
- Repair notes: `crm_providers.dart`, `crm_customer_page.dart`, `task_detail_page.dart` and `task_providers.dart` refresh mounted projections with current authority. `crm_workspace_test.dart` covers partial expiry, an open drill-down, a superseded request and a mounted task whose link disappears while ordinary controls remain. `flutter test --no-pub --exclude-tags=real_backend --reporter expanded` passed (332 passed, 32 live-fixture skips).
- Reverification notes: Verified summary-driven projection refresh and reran the focused widget cases for partial expiry, open dialog, superseded response and retained task controls. Chapter 1 confirmed live expiry using the same session.

### V-002: Store cards omit the required order summary and ordering

- Category: implementation
- Severity: high
- Requirement: Customer profiles and generic business records, “Review several sources and continue a follow-up”
- Evidence: [CrmService.java](../../../backend/src/main/java/cn/pandora/crm/CrmService.java#L630), [V43 store field definitions](../../../backend/src/main/resources/db/migration/V43__customer_crm_sources_and_field_permissions.sql#L249), [Flutter source card](../../../flutter/lib/features/crm/crm_customer_page.dart#L184).
- Expected: A collapsed store card shows readable membership expiry and latest order status. Expanded orders are sorted by placement date and show readable product, order status and payment status.
- Actual: The query orders details by creation timestamp and ID. Order status is stored as a detail field, while the collapsed card prints the summary map only. Each expanded row takes the first three map entries without targeting product, order or payment status. The dialog renders the fields available on the individual order.
- Repair guidance: Build the store summary and row presentation from the permitted projections and order by authorized placement dates without deriving information from restricted fields.
- Acceptance checks: Check two synthetic orders whose import and placement orders differ, with both a full reader and a limited field reader.
- Repair status: verified-resolved
- Repair notes: `CrmService.java` orders projected storefront details by permitted placement dates and emits the permitted latest status. `crm_customer_page.dart` uses the storefront fields explicitly. `check_apply_crm_chapter3.py` checked differing creation and placement orders for full and restricted readers (126 checks passed). `crm_workspace_test.dart` checked the rendered storefront summary and readable order fields.
- Reverification notes: Live chapter 3 and the focused Flutter tests passed. The test fixture orders records differently by creation and placement and checks that an unreadable placement date does not reorder the results or supply a latest status.

### V-003: Flutter import omits required preview information and drops workflow state

- Category: implementation
- Severity: high
- Requirement: Excel import by information source, all three scenarios, and task 4.3
- Evidence: [CRM workspace authority loading](../../../flutter/lib/features/crm/crm_workspace_page.dart#L43), [import rendering](../../../flutter/lib/features/crm/crm_import_page.dart#L188), [confirm path](../../../flutter/lib/features/crm/crm_import_page.dart#L150), [API preview contract](../../../backend/src/main/java/cn/pandora/crm/CrmImportService.java#L838), [API batch contract](../../../backend/src/main/java/cn/pandora/crm/CrmImportService.java#L1069).
- Expected: Keep workbook selection and preview available while authority remains valid. Show failure reasons, new customer type, card and detail changes and source rows, and allow the confirmed result to be read back.
- Actual: The view displays detail key and action but omits detail diffs and corresponding rows, omits the proposed customer kind and does not render the batch-level `error` object. Every authority refresh swaps the workspace child for a loading page. That disposes the stateful import view and discards its workbook or batch. Confirmation triggers the same refresh immediately after saving a result in local state, and the page never reads the durable batch back.
- Repair guidance: Retain the active workflow across successful authority refreshes, clear it when authority is lost, render the returned decision data, and read back confirmed batch state.
- Acceptance checks: Exercise the UI through a failed header, an existing order amount update, a new enterprise selection and a successful confirmation across an ordinary permission refresh.
- Repair status: verified-resolved
- Repair notes: `crm_workspace_page.dart` retains the import while founder authority refreshes. `crm_import_page.dart` and `CrmImportService.java` expose header failures, proposed type and source and row changes, and read back the confirmed batch. `crm_workspace_test.dart` exercised a bad header, existing order amount change, enterprise resolution, ordinary authority refresh, durable readback and loss of founder access. The Flutter suite and chapter 3 integration checks passed.
- Reverification notes: Independently reran the import widget case and the full chapter 3 suite. The view retains the preview during a same-authority refresh and reads the confirmed batch from its durable API.

### V-004: Permission refresh resets report filters and interrupts CRM paging

- Category: implementation
- Severity: medium
- Requirement: Independent Flutter customer browsing, Customer follow-up reporting, and Optional customer link selection
- Evidence: [workspace authority branch](../../../flutter/lib/features/crm/crm_workspace_page.dart#L54), [report state and paging](../../../flutter/lib/features/crm/crm_workspace_page.dart#L272), [authority poll](../../../flutter/lib/features/crm/crm_providers.dart#L32).
- Expected: Users can reach authorized later pages and keep the selected owner and overdue filters across routine refresh with unchanged permission.
- Actual: The clients now follow `nextOffset` and the immediate-response widget tests reach later pages. During an ordinary summary refresh, the workspace replaces customer and report content with its loading page. That disposes the current report, which defaults the filters on re-creation, and discards any pending page loads from the disposed widgets. The independent widget probe observed the overdue switch become false after a delayed refresh returned the same allowed report summary.
- Repair guidance: Retain filter state and allow paging to complete across routine authority checks while invalidating displayed content when applicable permissions change.
- Acceptance checks: Mount the report with fake `GET /crm/summary` returning `entryVisible=true, report=true`. Set the overdue switch. At the five-second poll hold the summary response for one frame, then complete it with identical authority. The switch and query must remain overdue. Also verify a customer or report load with a page response spanning the poll interval can reach later rows and reconcile with totals.
- Repair status: verified-resolved
- Repair notes: `crm_workspace_page.dart` keeps customer and report views mounted while an authority refresh runs and replaces their results when the account or effective grants change. `crm_workspace_test.dart` holds a later report page across a delayed same-authority poll, checks that the owner and overdue filters survive and the rows reconcile with totals, then verifies that a grant change removes the prior rows. The full local Flutter suite passed (334 passed, 32 live-fixture skips), and focused static analysis passed.
- Reverification notes: The earlier independent overdue-filter probe now passes. The current widget fixture retained the selected owner and overdue filter while a later page remained pending across a five-second CRM poll, then reconciled both rows with the report total. A subsequent CRM grant change cleared the earlier rows. Foreground data revalidation is covered by V-007.

### V-005: Task form hides Clear when removal is authorized without link read

- Category: implementation
- Severity: medium
- Requirement: Optional customer link on existing tasks and the design decision to display permitted actions
- Evidence: [task form reads projected link](../../../flutter/lib/features/tasks/presentation/task_form_page.dart#L197), [Clear predicate](../../../flutter/lib/features/tasks/presentation/task_form_page.dart#L1049), [remove authorization](../../../backend/src/main/java/cn/pandora/crm/CrmPermissions.java#L220), [task edit capability](../../../backend/src/main/java/cn/pandora/task/TaskService.java#L2430).
- Expected: An authorized editor with customer-name read and link remove can clear the link. The task response continues to project the customer only when the separate link-read grant applies.
- Actual: Backend enforcement and the form now prevent clear or replace when the actor lacks remove. For an authorized remover who lacks link read, the API can expose `customerId` in `editableFields` while correctly omitting the customer projection. The form initializes its link ID from that projection and requires a populated ID to show Clear. The independent widget probe showed Clear for the read-plus-remove control and found zero Clear buttons with the authorized remove-only response.
- Repair guidance: Make authorized clear available without using the customer read projection as a prerequisite. Preserve the independent read gate for customer details.
- Acceptance checks: Mount `TaskEditPage` for an editable published task. Fake task detail with `editableFields` containing `customerId` and no customer projection. Return the scoped name and link-remove grants from CRM summary. Verify Clear is offered and emits explicit null. Verify the name and link remain hidden and add-only cannot clear.
- Repair status: verified-resolved
- Repair notes: `TaskService.java` exposes a detail-only boolean when the editor can clear the current link. `task_record.dart` and `task_form_page.dart` use the current, version-matched capability for an unprojected link. `task_form_test.dart` verified the add-only and remove-only controls and the explicit null PATCH without a customer projection. `check_apply_crm_chapter2.py` verified that an authorized remover receives the capability without customer identity, can initiate removal after link read is revoked, and loses the capability after approval. All 143 live chapter 2 assertions, 264 backend tests and 334 Flutter tests passed.
- Reverification notes: The widget test verified Clear is unavailable without the capability, appears for an authorized remover without a link projection and submits explicit null. Chapter 2 independently verified removal approval and that the capability disappears after the link is cleared.

### V-006: Pre-upgrade ordinary task retries receive authorization conflicts

- Category: implementation
- Severity: medium
- Requirement: Optional customer link on existing tasks, ordinary and existing-client task compatibility and preserved idempotency
- Evidence: [Writes.java](../../../backend/src/main/java/cn/pandora/common/Writes.java#L75), [V44 migration](../../../backend/src/main/resources/db/migration/V44__task_customer_links.sql), [TaskController.java](../../../backend/src/main/java/cn/pandora/task/TaskController.java#L154). The pre-CRM implementation in `git show e7f3dd0^:backend/src/main/java/cn/pandora/common/Writes.java` stored `_authzVersion` only. V44 adds the organization version without backfilling cached results.
- Expected: A retry of an ordinary pre-upgrade task mutation retains the existing idempotency behavior while replay of CRM-sensitive writes remains fenced.
- Actual: The shared replay guard returns 409 `AUTHORIZATION_CHANGED` when `_linkVersion` is absent, including a still-authorized unlinked task write made before V44. The new organization version also invalidates unrelated post-upgrade write results on grant changes, as disclosed by apply. Chapter 2 exercises the intended linked-write invalidation, but does not check an ordinary pre-upgrade retry.
- Repair guidance: Preserve valid ordinary replay behavior across migration and keep authorization checks for CRM-sensitive outcomes.
- Acceptance checks: Verify an unchanged-authority task write created before V44 replays once after upgrade. Verify retries of link changes continue to honor current authority.
- Repair status: verified-resolved
- Repair notes: `Writes.java`, `TaskController.java` and `TaskService.java` preserve ordinary replay and recheck authority on actual customer-link changes. `check_apply_crm_chapter2.py` covered legacy-format replay after a grant change, linked retry rejection and duplicate prevention. A separate loopback check built `58bd3a4`, submitted an ordinary task on V42, upgraded the same disposable database through V44 and replayed with the same authenticated request. It returned the original response and retained one task version. `mvn -o -B -ntp test package` passed all 264 tests.
- Reverification notes: Independently built `58bd3a4` and used a fresh synthetic V42 database to exercise an actual migration through V45. Verified the original response had no saved link version, then checked HTTP 201, response equality and one task version after replay. Chapter 2 independently retained linked-write protection.

### V-007: Foreground return skips report data revalidation

- Category: implementation
- Severity: high
- Requirement: Independent Flutter customer and business workspace foreground revalidation and Customer follow-up reporting under current task-read authorization.
- Evidence: [workspace resume and retained state](../../../flutter/lib/features/crm/crm_workspace_page.dart#L54), [report request lifecycle](../../../flutter/lib/features/crm/crm_workspace_page.dart#L297), [CRM summary inputs](../../../backend/src/main/java/cn/pandora/crm/CrmPermissions.java#L265), [report access checks](../../../backend/src/main/java/cn/pandora/crm/CrmTaskQueryService.java#L164).
- Expected: Foreground return revalidates the report results while preserving the selected filters.
- Actual: Resume invalidates the CRM summary provider. An unchanged CRM authority key keeps the report mounted and restores its loaded rows after the summary resolves. The summary checks CRM grants, while the report endpoint independently checks task visibility. A widget probe observed a new summary request on resume and a report request count that stayed at one.
- Repair guidance: Revalidate report data on foreground return while preserving filter state and the ordinary same-authority polling behavior verified in V-004.
- Acceptance checks: Mount an allowed report with a fixed CRM summary in a widget test. Set a report filter and send the inactive and resumed lifecycle events. Verify a new report request uses the selected filter and that its response supplies the rendered totals and details.
- Repair status: verified-resolved
- Repair notes: `crm_workspace_page.dart` refreshes the mounted report on foreground return using its existing filter state and request guards. `crm_workspace_test.dart` reproduced the missing request and verifies that the foreground reload keeps the owner and overdue filters, hides stale rows during the reload, and displays the returned rows and totals. The focused CRM and task-form suite passed all 17 tests, including unchanged-authority polling during pagination. Targeted Flutter analysis and strict OpenSpec validation passed.
- Reverification notes: The previously failing lifecycle probe now passes. The current report widget test independently confirmed a fresh request carries both selected filters, stale rows are absent while it runs, and the new response supplies rendered rows and totals. The earlier delayed-poll probe also passed.
