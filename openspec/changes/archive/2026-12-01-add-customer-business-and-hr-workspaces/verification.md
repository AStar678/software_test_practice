# Implementation Verification

- Change: add-customer-business-and-hr-workspaces
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-01T13:36:52+08:00
- Implementation roots: `/home/rmy/桌面/panDuola`
- Verified revision: `f7820f1`, dirty worktree

## Summary

Re-verification passes. The three prior findings are resolved with current code and fresh tests: the stats-only workspace no longer asserts, revoked statistics are cleared and account-epoch fenced, and pending/happened rosters now require effective placed employees. Full backend and Flutter suites, the isolated customer/HR acceptance run, HR first-change/stale-contract checks, inactive/future expiry checks and former-employee statistics all pass.

Residual non-blocking risks: high-concurrency quota fulfillment was not stress-tested; the browser suite creates a contract but does not drive a UI PDF upload/download (the API private-file path is covered); HR reminder behavior for an inactive employee is covered by API probe rather than a seeded demo record.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| ------------- | ---------------------------------------------- |
| Implementation/planning root | `/home/rmy/桌面/panDuola`; Git-tracked and non-ignored untracked files; exclusions `audit/*`, `.vscode/*`, `flutter/.vscode/*`; 1,190 files |
| Previous saved state | SHA-256 `ba85100236f638873700945eecae4309af22260a9893fee751def01d2c362b42`; comparison reported four modified files below |
| Current before/after snapshot | `/tmp/opencode/add-customer-business-reverify-before.json` and `-after.json`; both SHA-256 `5684955d4c312484d38b526fb5fd2594c4c3d6436b0644b0f65f97b4f08b7ce8`; compare exit 0 |
| `verification-state.json` | Copied from the final after snapshot; SHA-256 `5684955d4c312484d38b526fb5fd2594c4c3d6436b0644b0f65f97b4f08b7ce8` |

Incremental comparison against the previous state identified exactly four modified inputs: `backend/scripts/check_apply_customer_business_and_hr.py`, `backend/src/main/java/cn/pandora/business/BusinessService.java`, `flutter/lib/features/business/presentation/business_pages.dart`, and `flutter/test/features/business_workspace_test.dart`. No planning artifacts or unrelated implementation files changed.

Capture command:

```text
python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture \
  --root /home/rmy/桌面/panDuola \
  --exclude 'audit/*' --exclude '.vscode/*' --exclude 'flutter/.vscode/*' \
  --output <snapshot.json>
```

Reused evidence: the HR browser check (18/18), offboarding acceptance (108/108), admin lifecycle browser (41/41), admin login-phone browser (18/18), prerequisite task workflow acceptance (105/105), and packaged web-resource check (15/15) were not rerun because their implementation/config inputs are unchanged by the repair. The directly affected backend, Flutter and customer/HR acceptance checks were rerun.

## Apply Handoff Review

`openspec/changes/add-customer-business-and-hr-workspaces/implementation-notes.md` identifies the change, repository and revision `f7820f1`, but predates the repair and still reports 17/17 without describing the three fixes. Treat its implementation map as historical context; current code/tests and this verification are authoritative. Its reminders about API-vs-Flutter coverage, cross-company isolation, dynamic expiry dates and generated audit files were rechecked as noted below.

| Reminder | Disposition |
| -------- | ----------- |
| API acceptance is not a full Flutter end-to-end run | Confirmed; new focused widget tests cover the repaired single-view, revocation and late-epoch behavior. |
| Quota concurrency was not tested at high concurrency | Still unverified; residual risk. |
| Cross-company isolation lacked a populated second-company API run | Previously exercised; unchanged by this repair. |
| Expiry dates are dynamic around midnight | Rechecked with current-date fixture; no issue. |
| Inactive/former employee contracts are not seeded | Rechecked with isolated inactive/future contract probe; excluded as expected. |
| Generated audit files and pre-existing launch config | Confirmed; unrelated to acceptance behavior. |

## Checks

| Command or inspection | Result | Notes |
| --------------------- | ------ | ----- |
| `openspec validate "add-customer-business-and-hr-workspaces" --type change --strict --json --no-interactive` | PASS | 0 issues |
| Snapshot compare against previous state | PASS | Four expected files changed; no other scope changes |
| Snapshot before/after current verification | PASS | Identical SHA-256; 1,190 files; exit 0 |
| `mvn -o -B -ntp test` (`backend/`) | PASS | 259 tests, 0 failures/errors/skips |
| `flutter test --no-pub --reporter compact` (`flutter/`) | PASS | 312 passed, 32 skipped, 0 failed |
| `dart analyze` (`flutter/`) | PASS | No issues |
| `python3 scripts/check_apply_customer_business_and_hr.py` (`backend/`) | PASS | 65/65; includes inactive owner/participant rejection |
| Isolated HR first-change/contract fixture | PASS | Restricted HR login 403 on data; password change succeeds; stale contract update 412; future/inactive contracts excluded from expiry |
| Isolated former-employee statistics probe | PASS | Former employee still returns ownerCount 1 / total 1 |
| Reused: HR browser check | PASS | 18/18; no HR/admin inputs changed |
| Reused: offboarding / admin lifecycle / login-phone / prerequisite / web resources | PASS | 108/108, 41/41, 18/18, 105/105, 15/15; unchanged inputs |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| ---------------------- | -------- | ------ |
| Independent Flutter workspace / Enter only the new workspace from Me | Stats-only widget regression; full Flutter suite | PASS |
| Independent Flutter workspace / Invalidate a mounted workspace on revocation | 403-clears-result and late-account-epoch widget tests | PASS |
| Customer profiles / Model a salon involving multiple companies | Acceptance multi-customer and scoped visibility checks | PASS |
| Membership eligibility / Review an annual pass and an outstanding service | Acceptance quota/completion/overage/future/idempotency checks; Flutter display tests | PASS |
| Employee contribution reporting / Count participation once and preserve a former employee's history | Acceptance count/paging; current former-employee stats probe | PASS |
| Employee contribution reporting / Read contributions without customer access | Stats-only records 403; no customer/title in stats | PASS |
| Founder permissions / Grant one customer without changing the organization role | Selected grant/scoped read acceptance | PASS |
| Founder permissions / Deny delegation and stale replay | Non-founder 403; revoke/regrant replay 409 | PASS |
| Founder permissions / Do not combine a broad read scope with a narrow write grant | Old/new association rejection acceptance | PASS |
| Synthetic customer demos / Demonstrate different examples using the same workflow | Demo preparation and empty normal/upgrade check | PASS |
| Dedicated HR workspace / Separate console work by authenticated identity | HR browser 18/18; route checks | PASS |
| Dedicated HR workspace / Enforce first change and revoke HR access | Isolated first-change probe; revocation and old-session rejection | PASS |
| Employee files / Read updated organization information without expanding identity access | Acceptance/browser no phone/email/id; duties/version | PASS |
| Authorized contracts / Preserve previous contract and downloadable material on renewal | Acceptance renewal/download | PASS |
| Authorized contracts / Reject invalid or stale contract changes | Non-PDF, cross-employee renewal, stale version 412 | PASS |
| PC expiry / Distinguish expiry boundaries and renewal coverage | 29/30-day acceptance; future/inactive fixture; renewal-chain suppression | PASS |
| Synthetic HR demos / Prepare an isolated HR demonstration | Demo counts/grant/attachments; repeat-prepare skip | PASS |
| Modified Organization and administration / all scenarios | Reused 105/108/41/18 prerequisite evidence; unchanged inputs | PASS |
| Generic business owner/participant eligibility | Acceptance rejects inactive owner/participant; fixture 400 | PASS |

## Findings

### V-001: Single-permission workspace throws a NavigationBar assertion

- Category: implementation
- Severity: high
- Requirement: Independent Flutter customer and business workspace / Enter only the new workspace from Me; Founder-managed functional permissions and customer scopes.
- Evidence: `flutter/lib/features/business/presentation/business_pages.dart:88-135` previously always built `NavigationBar`; a single-view summary asserted `destinations.length >= 2`.
- Expected: A single authorized view opens normally without a crash/assertion.
- Actual: The stats-only workspace failed to render.
- Repair guidance: Mount the internal navigation bar only when more than one view exists.
- Acceptance checks: Stats-only widget test opens and renders without exception; full suite remains green.
- Repair status: verified-resolved
- Repair notes: Conditional `NavigationBar`; stats-only regression added in `flutter/test/features/business_workspace_test.dart`. `flutter test --no-pub test/features/business_workspace_test.dart` passed 10/10; full Flutter suite 312 passed / 32 skipped; `dart analyze` clean.
- Reverification notes: Current stats-only test passes. The actual single-view case is employee-stats; customer-read also exposes the records view under current summary logic and remains covered by existing customer tests.

### V-002: Stats view retains old data after revocation and lacks the account-epoch guard

- Category: implementation
- Severity: medium
- Requirement: Independent Flutter customer and business workspace / Invalidate a mounted workspace on revocation; task 3.1 and 3.3 refresh/revocation behavior.
- Evidence: `_StatsView` previously left `_result` rendered after a failed re-query and had no `accountEpochProvider` capture.
- Expected: Revocation clears old statistics; late responses from an old account epoch are discarded.
- Actual: Old counts remained after 403; late stats could populate the current view.
- Repair guidance: Clear result/employee state on failed re-query, capture the epoch, discard mismatches, and invalidate permissions on 403.
- Acceptance checks: 403 re-query removes old counts; late epoch response is discarded; full suite remains green.
- Repair status: verified-resolved
- Repair notes: `_StatsView` now captures the epoch, clears `_result` before queries, discards mismatches, and invalidates `businessPermissionsProvider` on 403. Revocation and late-epoch widget regressions added. Full Flutter suite 312 passed / 32 skipped.
- Reverification notes: Both focused tests pass in the full suite; no stale count remains and the late response is ignored.

### V-003: Pending business records accept inactive owners and participants

- Category: implementation
- Severity: medium
- Requirement: Customer profiles and generic business records / business owner and participants SHALL be selected from active employees; task 2.5 pending-owner correction.
- Evidence: `BusinessService.validateRoster` previously checked active status only for happened records; pending records accepted inactive users.
- Expected: New/changed pending rosters reject inactive/ineffective owners and participants; stale pending owners remain repairable.
- Actual: Inactive owners could be persisted through the API.
- Repair guidance: Require effective placed employees for new/changed rosters and happened rosters; preserve repair of unchanged stale owners on non-happened edits.
- Acceptance checks: Inactive owner/participant create/update returns Chinese validation failure and writes nothing; active replacement succeeds.
- Repair status: verified-resolved
- Repair notes: `BusinessService` now requires active user/principal plus placement for effective roster changes; candidate search preserves active/placed filters with a query. Acceptance script extended to 65 checks. Isolated fixture returns 400 `INVALID_INPUT`; backend tests 259 pass.
- Reverification notes: Current acceptance rejects inactive owner and participant and writes no rows; full backend suite passes.
