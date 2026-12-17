# Implementation Verification

- Change: `refine-admin-hr-workflows`
- Schema: `spec-driven`
- Verdict: PASS
- Verified at: 2026-12-17T10:56:31+08:00
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice`
- Verified revision: `1bc5e7c5cdf15359e52540552f990c4774d5b515` with uncommitted implementation, test and spec changes

## Summary

All mandatory scenarios passed independent verification. The HR position rule is consistent across the amended requirements and implementation. A linked renewal only suppresses the original when it covers the day after the original effective cutoff. All seven findings are verified resolved.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| Repository root | Implementation and planning share one root. The pre-sync capture matched the previous reported SHA-256 `e51e24b2c86b3eea9a0001e8dad591a3cd8b61d696765bd61a5b03de12dbd201`. |
| Incremental input delta | Sync modified only the `hr-workspace` and `pandora-requirements-aligned-prototype` main specs. Three modified and two added requirements match the previously verified delta exactly. Every other requirement, both purposes and all existing scenario headings were preserved. |
| Current inventory | 981 tracked or unignored files, captured after sync and before the archive move. `verification-state.json` SHA-256 `edfb135ff03c5b8720093dcbf6a655d09c7c8d726e9c5510342ca1a4be2f1c3f`. |

This round independently checked the main-spec merge, reran strict change validation and validated all main specs. Reused the prior independent Maven, browser and MySQL results across all mandatory scenarios. The snapshot comparison established that implementation, fixtures, dependencies, configuration and controlling delta scenarios were unchanged. The MySQL checks used synthetic identities with Feishu HTTPS routed to a closed loopback port and no SMS handset connected.

The pre-sync and post-sync comparison identified the two main specs. The before/after comparison for this verification round exited 0 with no input drift. Git metadata and workflow handoff, report and state files are excluded automatically.

```sh
snapshot=.agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py
python3 "$snapshot" capture --root "$PWD" --exclude 'audit/*' \
  --exclude 'notebooks/*' --exclude 'output/*' --exclude 'backend/target/*' \
  --output "<temporary-snapshot.json>"
python3 "$snapshot" compare "<previous-state.json>" "<before.json>"
python3 "$snapshot" compare "<before.json>" "<after.json>"
```

## Apply Handoff Review

[implementation-notes.md](implementation-notes.md) names the correct change and schema. Its Windows path and dirty `afc51ae7` revision describe the original apply session. The independent results below apply to the recorded snapshot.

| Reminder | Disposition |
| --- | --- |
| Exercise V53 and authenticated HTTP response shapes | The current JAR started on an empty disposable schema through V53. Real authenticated position, expiry, preview and confirmation responses were checked. The populated V52 upgrade was verified independently in an earlier round. |
| Confirm both automatic scanners still run | Both Spring scanners enqueued fixture reminders, kept all uncovered originals and omitted the three covered originals. Manual confirmation after the schedulers ran returned zero additional items for both channels. |
| Recheck concurrent contract edits and binding changes | Prior independent MySQL checks retained. With the organization row lock held, effective termination and Feishu rebind invalidated overlapping confirmations after commit. Concurrent same-token requests produced one enqueue and one replay per channel. Current verification rechecked candidate coverage and scheduler deduplication through the modified helper. |

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec status --change refine-admin-hr-workflows --json` and `openspec instructions apply --change refine-admin-hr-workflows --json` | Passed | Repo-local spec-driven change, all six tasks checked. |
| `openspec validate refine-admin-hr-workflows --type change --strict --json --no-interactive` | Passed | One valid change, no issues. |
| `openspec validate --specs --json --no-interactive` and main-spec comparison | Passed | All four main specs valid. Verified all five delta requirement blocks exactly match the merged main specs and all other requirements were preserved. |
| `mvn -o -B -ntp -Dmaven.repo.local=.runtime/m2 test package` from `backend` | Passed, retained | 310 tests, zero failures, errors or skips. Built the Spring Boot JAR. Loopback was enabled for local HTTP fixtures. |
| Packaged JAR on disposable MySQL 26.10 using `fixed_model_fixture.Fixture` | Passed, retained | Admin position write and HR readback, legacy HR write rejection, atomic mixed-field rejection, seven-case renewal matrix across three endpoints, scheduled coverage and readback of both outbox counts. The executable renewal matrix was `check_renewal_coverage` in `backend/scripts/check_apply_hr_onboarding_contracts.py`. |
| `node backend/scripts/check_apply_customer_business_hr_browser.js` | Passed, retained | Real Chrome served by the disposable JAR. Exercised HR reads, position read-only behavior, old write refusal, bound duties and contract updates, and late responses. |
| `node backend/scripts/check_apply_refine_admin_hr_browser.js` | Passed, retained | Same served page, mocked API. Exercised search ordering, review scope and cancellation, effective expiry, plan review and both save recovery flows. |
| `git diff --check` and snapshot comparison | Passed | No whitespace errors or input changes during verification. |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Employee files built on current employee identities / Read updated organization information without expanding identity access | Real administrator plan set a new position and HR read it back. HR's old PATCH returned 410 and a mixed duties, phone and position payload returned 400 while leaving the full test profile unchanged. Real Chrome displayed the current position without editing controls. Retained earlier MySQL results for a department transfer, duties audit, stale version rejection, and sensitive fields omitted from HR search and detail. | Passed (V-001, V-006). |
| Employee files built on current employee identities / 搜索乱序 | Chrome exercised older successes and errors, account switch, and blocked stale row actions. | Passed. |
| HR actions follow the displayed employee / Keep the selected employee when responses complete out of order | Real Chrome held employee A's requests, rendered B ahead of A, then verified duties and contract writes only affected B. B's position remained bound to the displayed record. | Passed (V-006). |
| HR actions follow the displayed employee / Ignore a response after leaving the employee file | Chrome verified late reads do not reopen a departed view, and a late duties save does not replace the reopened form's unsaved content. | Passed (V-006). |
| PC contract expiry reminders / Distinguish expiry boundaries and renewal coverage | All three authenticated endpoints retained originals with early-ending, late-starting, shortened or coverage-day-terminated renewals. They omitted originals with exact-day, open-ended or termination-after-coverage renewals. The schedulers matched those outcomes. Retained prior live 30/0/-1 day and excluded-record results. Chrome rechecked the 17-day default and zero-day override. | Passed (V-004, V-007). |
| PC contract expiry reminders / Use the effective term and termination date | Real Chrome archived an amendment and loaded the expiry page. Mocked Chrome rendered the effective date and consistent remaining days. Retained prior real HTTP evidence that a future amendment leaves the original date in effect and an effective termination is excluded. Renewal matrix checked the effective cutoff and successor term as of the coverage date. | Passed (V-002, V-004, V-007). |
| PC contract expiry reminders / 核对提醒 | Current Chrome rendered distinct equal-count scopes and cancelled with no scan. The real previews reflected renewal eligibility and both manual confirms after scheduled scans added zero rows. Retained prior checks for target redaction, changed review invalidation, actor/channel/expiry binding and same-token replay. | Passed (V-002, V-003, V-007). |
| Review organization changes before submission / Cancel or revise | Chrome exercised reason display, cancellation, changed drafts, stale version and successful submission. The current live admin plan saved the requested position. Prior authenticated 412 remained applicable. | Passed. |
| Separate save and refresh results / Refresh fails after save | Chrome exercised read-only retries after successful writes and visible login feedback after session loss for both workflows. Prior write-failure evidence remained applicable. | Passed (V-005). |

## Findings

### V-001: The HR console directory returns full login phone numbers

- Category: implementation
- Severity: high
- Repair status: verified-resolved
- Repair notes: Updated `OrganizationService.java` and the HR search prompt in `admin.html`. On disposable MySQL, authenticated HR and administrator searches with the same name, department and status filters returned the same employee. The HR projection omitted phone, email and identity-document keys. The administrator projection retained the stored phone and existing document metadata. The baseline reproduced the disclosure. Maven passed 310 tests.
- Reverification notes: Authenticated searches against the current JAR omitted the phone and identity keys for HR, retained the administrator projection, and disabled HR search by phone and full identity number.

### V-002: SMS and Feishu review use obsolete contract terms

- Category: implementation
- Severity: high
- Repair status: verified-resolved
- Repair notes: Added `ContractExpiry.java` and shared eligibility across `HrService.java` and `ContractReminderCandidates.java`. Manual confirmation passes the revalidated list to the existing channel enqueue logic. Updated both channel service tests and `ReminderConfirmationTest.java`. On disposable MySQL, both previews matched the expiry response's effective cutoff, ignored a future term, and excluded a seamless renewal. After an effective termination and replacement candidate, both confirmations returned 409 and the SMS ledger and Feishu outbox were empty. Maven passed 310 tests.
- Reverification notes: Both channels used a 5-day effective end instead of the 25-day base end, excluded a terminated or extended contract, and rejected confirmations that overlapped a committed effective termination. Both automatic scanners ran and deduplicated. Renewal coverage was rechecked in V-007.

### V-003: Confirmation shows counts without the reviewed notification scope

- Category: implementation
- Severity: high
- Repair status: verified-resolved
- Repair notes: `ReminderConfirmation.java` projects contract code, cutoff, subject, recipient, relationship and readiness from the token's candidate list. `admin.html` renders that scope. Disposable MySQL returned distinct equal-count scopes for both channels with no phone or open ID keys in the scope. `node backend/scripts/check_apply_refine_admin_hr_browser.js` confirmed that both review dialogs showed two different equal-count scopes and cancellation sent no scan request.
- Reverification notes: The authenticated previews returned different scopes with the same counts and omitted raw phone numbers and open IDs. Chrome rendered two distinct equal-count reviews in each channel and cancellation sent no scan.

### V-004: The expiry table shows the base date and overrides the configured default

- Category: implementation
- Severity: medium
- Repair status: verified-resolved
- Repair notes: Updated `admin.html` and its Chrome regression. With a 17-day default on the disposable backend, the expiry endpoint returned warningDays 17, effective cutoff 2026-12-22 and five days left for a base cutoff of 2027-01-11. The Chrome check asserted that the first request omitted days, the rendered filter showed 17, the row showed the effective cutoff and five days, and an explicit zero-day filter was sent.
- Reverification notes: The real endpoint returned a 17-day default and a 5-day remaining interval from the effective date. Chrome first omitted the query override, displayed 17 and the effective cutoff, then issued an explicit zero-day filter.

### V-005: Save recovery feedback is missing from the visible workflow

- Category: implementation
- Severity: medium
- Repair status: verified-resolved
- Repair notes: Added the organization read-only retry and shared post-save feedback in `admin.html`. `node backend/scripts/check_apply_refine_admin_hr_browser.js` exercised both visible retry controls after simulated 500 readbacks and confirmed one write per operation. Both 401 readbacks exited to the login screen and displayed the confirmed-save outcome.
- Reverification notes: Both visible retry controls recovered from read failures without another write. A 401 after a successful write made the saved-but-refresh-failed message visible at login in both workflows.

### V-006: The HR position write had incompatible acceptance requirements

- Category: planning
- Severity: medium
- Repair status: verified-resolved
- Reverification notes: The HR delta updates both requirements to make the position display read-only and keep duties and contract writes bound to the displayed employee. The current JAR returned 410 for the old HR position route and 400 for a mixed duties and formal-fields request without changing the employee profile. An administrator could still change the position, and HR read back the result. Real Chrome exercised both selected-employee scenarios against the updated implementation.

### V-007: A linked renewal could hide an original even when its end left a gap

- Category: implementation
- Severity: medium
- Repair status: verified-resolved
- Repair notes: Updated `ContractExpiry.java` to check the successor's effective term on the day after the original's effective cutoff. Added seven cases to `check_apply_hr_onboarding_contracts.py` and ran the renewal check against authenticated expiry, SMS preview and Feishu preview on disposable MySQL with delivery disabled. All three endpoints reproduced the defect on the prior JAR and passed on the rebuilt JAR. The cases covered early end, exact-day coverage, late start, open-ended renewal, amended terms, and termination on or after the coverage day. `mvn -o -B -ntp -Dmaven.repo.local=.runtime/m2 test package` passed all 310 tests. Strict OpenSpec validation and `git diff --check` passed.
- Reverification notes: The current JAR returned the expected originals from the expiry list and both preview routes for all seven cases. The SMS and Feishu scheduled outboxes retained all four uncovered originals and excluded all three covered originals. Manual confirmation then added zero additional items for each channel.
