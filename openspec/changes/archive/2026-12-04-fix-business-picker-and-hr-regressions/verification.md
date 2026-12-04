# Implementation Verification

- Change: fix-business-picker-and-hr-regressions
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-04T11:27:26+0800
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice` (Flutter, backend and root `admin.html`)
- Verified revision: `03c4c4e` on `xzs_feature`, with uncommitted implementation and verification inputs captured in the snapshot

## Summary

Both findings were independently verified as resolved. Chrome confirmed that a completed save preserves duties and contract drafts entered after reopening the same employee's file. The live API returned identical denials for a caller without either grant. The real demo run verified first and repeat preparation, preserved edits, and rejected the older version. No mandatory acceptance gaps remain.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| Proposal, design, two delta specs and tasks | Read the current apply context. The snapshot confirms these inputs are unchanged since the prior verification. |
| Repository source, tests, configuration and OpenSpec inputs | 1,201 Git-tracked and non-ignored untracked files. Implementation and planning share one root. |
| Prior verification state | SHA-256 `3c33d072df829fa290f8384ad96ae4c6ca7bda6042bfb13c0e1db1c2af0443d1`, matched the pre-sync verification and capture. |
| Current `verification-state.json` | SHA-256 `021b7d5d28cb6ef672222d40dac37d33a35e41adfc3b524693a82562f59514a8`. This snapshot includes the synchronized main specs. |

Incremental verification after the main-spec sync. The snapshot comparison found exactly two modified inputs, `openspec/specs/customer-business-workspace/spec.md` and `openspec/specs/hr-workspace/spec.md`. Compared the synchronized requirement blocks against the verified deltas and confirmed exact matches. The existing headings, purpose and unrelated requirement blocks match the pre-sync specs. Implementation, tests, dependencies, configuration and the acceptance criteria are unchanged since the prior PASS. Retained that run's independent backend, live API, Chrome and demo evidence, along with the preceding independent Flutter evidence. No apply or repair results were counted as independent passes.

Captured with `python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture --root /Users/watuji/MyGitDev/software_test_practice --exclude 'audit/*' --exclude 'output/*' --exclude 'backend/.runtime/*' --exclude 'backend/target/*' --exclude 'flutter/.dart_tool/*' --exclude 'flutter/build/*' --output <temporary-json>`. The script automatically excludes the handoff, report and saved state. The previous state matched the pre-sync capture. Comparing pre-sync and post-sync captures returned exit 1 for the two main specs listed above. The post-sync capture matched the final check.

## Apply Handoff Review

The handoff identifies the correct change and project. It predates the two repairs; their notes below were checked independently.

| Reminder | Disposition |
| --- | --- |
| Rebuild the JAR after editing root `admin.html` | Rebuilt with `mvn -o -q package`. All live checks used that JAR. |
| Same-company occurred contributions support business-level limited detail | The live API verified another employee's contribution, exact summary fields, and refusal for a business without contributions. |
| Direct SQL integration and old manifest simulations require disposable databases | Ran with separate authorization on local loopback. Each script owned its random fixture database and cleaned it up. The old version check preserved all compared rows. |
| HR may load organization structure for filters | The live Chrome sign-in verified the HR console and the absence of administrator directory or management tabs. |
| Unfiltered Flutter tests need a live backend on port 8080 | Retained the previous independent Flutter component and unit suite and used the Java service acceptance for real HTTP coverage. The unrelated unfiltered suite was not rerun. |
| A record without linked customers never yields full detail | Confirmed the non-empty linked-customer gate remains in the repaired Java service. |
| No work deferred | The prior live evidence gaps are closed by the API, Chrome and demo runs. |

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec validate fix-business-picker-and-hr-regressions --type change --strict --json --no-interactive` | PASS | One valid change, zero issues. |
| `openspec validate --specs --strict --no-interactive` and main/delta block comparison | PASS | Four valid main specs. Both synchronized specs carry all four delta blocks, and unrelated requirements match the pre-sync version. |
| `mvn -o -q package` in `backend/` | PASS (reused) | Rebuilt the JAR with current Java and HTML. All 260 Maven tests passed. |
| `python3.13 backend/scripts/check_apply_customer_business_and_hr.py` | PASS (reused) | 85/85 on the real local Java service and MySQL. The no-grant denial, projections and revocation assertions passed. |
| `python3.13 backend/scripts/check_apply_customer_business_hr_browser.py` | PASS (reused) | 37/37 using real Chrome and MySQL. The earlier two-employee race, write destinations, leave cases and same-employee draft regression all passed. |
| `python3.13 backend/scripts/check_final_demo.py` | PASS (reused) | 107/107 using the real local service, MySQL and Chrome. Includes first and repeat preparation, HR lead login and saved edits, version reporting and old/mismatched identity refusal. |
| `flutter test --no-pub --reporter compact test/core test/features test/widget_test.dart` | PASS (reused) | Prior independent 320 tests, including the focused business picker and detail coverage. |
| `git diff --check` | PASS | No whitespace errors. |

The three Python commands ran against byte-for-byte copies of the scripts and the newly built JAR in a temporary tree with runtime configuration linked from the repository. `CHROME_BIN` pointed to the local Chrome executable. Generated reports were confined to that tree. Reproduce the checks using the listed scripts and a local test MySQL instance.

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Customer profiles and generic business records / Model a salon involving multiple companies | Real API checks exercise a multi-customer salon, linked customers, full visibility and a customer's out-of-scope records. Java trace confirms customer history and business detail use the effective scope. | PASS |
| Customer profiles and generic business records / Choose business staff across teams | Retained Flutter widget evidence for same-name search, organization groups, selected state, removal, single/multi-selection, exclusion, cancel and narrow layout. The shared edit path loads existing selections, and the task tests cover original selection behavior. | PASS |
| Employee business contribution reporting / Count participation once and preserve a former employee's history | Live SQL-backed statistics and pagination checks assert the owner/participant counts and eligible totals. The unchanged contribution queries read frozen facts by employee and date without an active filter. Candidate lookup includes inactive employees for stats, and status is checked when facts are frozen. | PASS |
| Employee business contribution reporting / Read contributions without customer access | Live API verified the five summary fields and ordinary customer access gate. Retained Flutter tests verified the limited view, absence of personal/client links and returning to the results. | PASS |
| Employee business contribution reporting / Resolve full details from the current customer scope | Live full, partial and revoked customer scopes returned the expected projections. Retained Flutter coverage checks replacement of full data on refresh after scope downgrade. | PASS |
| Employee business contribution reporting / Block detail reads outside contribution access | Live checks denied cross-company, pending, cancelled and missing-contribution records, and rejected insufficient grants after revocation. V-002 verified below. | PASS |
| HR actions follow the displayed employee / Keep the selected employee when responses complete out of order | Live Chrome delivered the two employee responses out of order and checked the targets of duties, position and contract writes. | PASS |
| HR actions follow the displayed employee / Ignore a response after leaving the employee file | Live Chrome covered leaving for the list and another tab, and leaving then reopening the same employee during a held write. Source inspection confirmed view and epoch checks across the save handlers and logout. V-001 verified below. | PASS |
| Synthetic HR demonstrations only / Prepare an isolated HR demonstration and Protect older and ordinary databases | Live demo verified version 4 in the manifest and CLI, HR lead sign-in and retained edits, good and wrong markers, old manifest refusal and preservation. Nonseed fixture startup and inspection of the explicit demo activation and migrations cover ordinary startup. | PASS |

## Findings

### V-001: A late save clears a newly reopened HR form

- Category: implementation
- Severity: medium
- Requirement: `hr-workspace` / HR actions follow the displayed employee.
- Repair status: verified-resolved
- Repair notes: `admin.html` now tracks `hrDetailInstance` per opened file view; leave/logout advance it, and `hrDetailIsCurrent(instance, epoch, id)` gates refreshes and local feedback in `saveHrDuties`, `createHrContract`, `saveHrPosition` and `uploadHrAttachment`. `openHrEmployee(id, instance)` preserves the instance for save refreshes and publishes reads only when request sequence, instance and account epoch still match. Extended `backend/scripts/check_apply_customer_business_hr_browser.js`/`.py` to hold a duties PATCH, leave to the list, reopen the same employee, enter new duties and contract-code drafts, release the response, and assert both drafts remain while the server received the save. Rebuilt the JAR (`pom.xml` packages root `admin.html`): `mvn -o -q package` PASS (260 tests). HR browser acceptance 37/37 PASS, report `audit/add-customer-business-and-hr-workspaces/hr-browser.json`; earlier two-employee order, write-target and leave cases still pass.
- Reverification notes: Real Chrome held the duties PATCH, returned to the list, reopened the same employee and entered fresh duties and contract-code drafts. Releasing the response preserved both drafts and the persisted earlier write. The view-instance and account-epoch checks were also traced in the other affected save handlers.

### V-002: Detail denial discloses business-record existence

- Category: implementation
- Severity: medium
- Requirement: `customer-business-workspace` / Employee business contribution reporting and Founder-managed functional permissions and customer scopes.
- Repair status: verified-resolved
- Repair notes: `BusinessService.businessRecord` now resolves `permissions.canReadBusiness(actor)` and calls `permissions.requireStats(actor)` before loading the row, so a caller with neither grant receives the same 403/FORBIDDEN whether or not the same-company record exists; authorized full/summary branches are unchanged and re-check current scope/contributions per request. Extended `backend/scripts/check_apply_customer_business_and_hr.py` with an app-session employee that has neither grant, comparing an existing inaccessible salon with an absent id (both 403/FORBIDDEN). Acceptance script 85/85 PASS, report `audit/add-customer-business-and-hr-workspaces/integration.json`; projection, partial-scope and revocation checks still pass.
- Reverification notes: The live HTTP check returned the same `403 FORBIDDEN` status and response body for an existing inaccessible business and an absent record. Full detail, partial scope, summary and revocation checks also passed.
