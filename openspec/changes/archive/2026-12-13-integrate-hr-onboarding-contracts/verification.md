# Implementation Verification

- Change: integrate-hr-onboarding-contracts
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-13T11:41:09+08:00
- Implementation roots: `/home/rmy/桌面/panDuola`, `/home/rmy/桌面/panDuola/backend`
- Verified revision: `4f308af` with dirty worktree

## Summary

Independent verification passed. The implementation covers the changed onboarding, contract, first-HR/founder, correction/material/history, permissions and expiry behavior. OpenSpec strict validation succeeds. The full backend suite, new HR integration suite, HR browser suite, administrator lifecycle API/browser regressions, CRM Excel import smoke checks, focused edge checks and expiry-boundary checks all pass.

No actionable findings remain. The test evidence is current for the recorded snapshot. Residual risks are limited to environments not exercised by this run (real third-party PDF viewers/OS file pickers and load beyond a two-request concurrency check).

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| ------------- | ---------------------------------------------- |
| Implementation and local planning root | `/home/rmy/桌面/panDuola`; 1,304 files in snapshot |
| Excluded | `audit/*`, `.vscode/*`, `flutter/.vscode/*`, `backend/.runtime/*`, `backend/target/*`, `flutter/build/*`, `dist/*` |
| Verification state | `verification-state.json`, SHA-256 `4cf97375edf7a34510abc8ee51a0e7a303db3ab316ea2fe6dcef9763b2e03919` |
| Snapshot scope | Full inventory baseline because this change had no prior verification state |
| Snapshot command | `python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture --root "/home/rmy/桌面/panDuola" --exclude 'audit/*' --exclude '.vscode/*' --exclude 'flutter/.vscode/*' --exclude 'backend/.runtime/*' --exclude 'backend/target/*' --exclude 'flutter/build/*' --exclude 'dist/*' --output /tmp/opencode/hr-verify-after.json` |
| Before/after comparison | `python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py compare /tmp/opencode/hr-verify-before.json /tmp/opencode/hr-verify-after.json`; exit `0`, no changed files |
| Reused evidence | None required; checks below were run in this verification round |

## Apply Handoff Review

`implementation-notes.md` exists, identifies the selected change and roots, and its revision `4f308af` matches the current HEAD. It was treated as implementation claims, not acceptance evidence.

| Reminder | Disposition |
| -------- | ----------- |
| PDF field parsing/appearance and real third-party viewers | Confirmed by PDFBox unit tests and synthetic browser file tests; real third-party viewer/flattened-scan behavior remains an environment residual risk, with the manual scan path available. |
| Browser file inputs use `DataTransfer` and a synthetic PDF | Confirmed limitation. Browser tests establish UI wiring; real OS picker behavior is unverified. |
| Existing V42 attachments are `legacy_attachment` and not inferred signed | Confirmed in V49 and `HrService`; new signed contract creation requires a signed PDF. |
| Old `POST /api/v1/admin/employees` is retired | Confirmed with `410 ONBOARDING_REQUIRES_SIGNED_CONTRACT` in API and browser regressions. |
| Older `check_apply_customer_business_and_hr.py` is stale | Confirmed stale/superseded by the current HR integration and browser scripts; not used as passing evidence. |
| Legacy JSON contract methods remain unused internally | Confirmed inspection; only multipart routes are exposed. No exposed bypass found. |
| V50 creator FKs to principals | Confirmed by migration tests and administrator first-HR/founder flows. |
| Untracked evidence and unrelated `.vscode`/launch config | Confirmed; excluded from snapshot. |
| No verification report edit by apply | Confirmed; this report was created by verification only. |

## Checks

| Command or inspection | Result | Notes |
| --------------------- | ------ | ----- |
| `openspec validate integrate-hr-onboarding-contracts --type change --strict --json --no-interactive` | PASS | 1/1 change valid, 0 issues. |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 test` (`backend`) | PASS | 298 tests, 0 failures, 0 errors, 0 skipped. |
| `python3 scripts/check_apply_hr_onboarding_contracts.py` (`backend`) | PASS | 34/34 checks; report `audit/integrate-hr-onboarding-contracts/integration.json`; empty/V42/V48 migrations, first HR, founder, HR onboarding, permissions, correction/amendment/termination, template. |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_customer_business_hr_browser.py` (`backend`) | PASS | 39/39 checks; HR login split, contract creation, correction, amendment, expiry, switching and late-response protection. |
| `python3 scripts/check_apply_admin_employee_lifecycle.py` (`backend`) | PASS | 110/110 checks; upgraded lifecycle, identity privacy, onboarding/offboarding and organization regressions. |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_admin_lifecycle_browser.py` (`backend`) | PASS | 40/40 checks; first-HR onboarding, initial password, directory, identity and offboarding UI. |
| `python3 scripts/check_apply_crm_chapter3.py` (`backend`) | PASS | 126 PASS, no FAIL; CRM Excel import and permissions regression. |
| `python3 scripts/check_apply_crm_chapter5.py` (`backend`) | PASS | 19/19 checks; manifest 6 repeat, CRM sources, grants, task links and retired legacy APIs. |
| Focused edge probe (disposable fixture, ports 18199/18200) | PASS | Pending-password HR blocked; revoked HR session rejected; cross-company admin rejected; concurrent first-HR returns exactly one `200` and one `409`. |
| Focused expiry probe (disposable fixture, port 18201) | PASS | Gap remains visible; covered renewal suppressed; open-ended suppressed; 30-day/today/yesterday boundaries produce expiring/expiring/expired. |
| HR attachment download probe (local demo, HR actor) | PASS | `200 application/pdf`, PDF bytes returned through authorized route. |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| ---------------------- | -------- | ------ |
| Import a labor contract during onboarding: Prefill and review a supported contract | PDF unit tests (`HrContractPdfServiceTest`); integration first-HR/daily onboarding; browser onboarding and contract UI | PASS |
| Import a labor contract during onboarding: Complete onboarding with a signed scan | Integration first-HR/daily uses a valid scan-style PDF with manual payload; first-HR browser flow | PASS |
| Import a labor contract during onboarding: Handle mismatches, invalid documents and cancelled previews | Unit tests for mismatch/non-PDF/oversized; preview/onboarding revalidation code; browser cancel/close and synthetic file replacement wiring | PASS |
| Establish the first authorized HR employee: Onboard the first authorized HR employee | Integration first-HR; admin first-HR browser; first-change/revoke edge probe | PASS |
| Establish the first authorized HR employee: Grant an existing employee and reject a concurrent bootstrap | Existing-grant path in admin UI/API; focused concurrent first-HR probe (one success, one `409`) | PASS |
| A dedicated HR workspace: Separate console work by authenticated identity | HR browser 39/39; admin browser 40/40; edge cross-company/identity checks | PASS |
| A dedicated HR workspace: Enforce first change and revoke HR access | Focused edge probe: pending-password HR request `403 PASSWORD_CHANGE_REQUIRED`; revoked HR request `403`; HR browser late/leaving protections | PASS |
| Contract records/private attachments: Preserve previous contract and downloadable material on renewal | Renewal relation in expiry probe; signed original retained in integration/termination; authorized download probe returns PDF; cross-company admin denied HR paths | PASS |
| Contract records/private attachments: Correct a record and archive contractual changes | Integration correction/amendment/termination; HR browser correction/amendment; events and terms inspected | PASS |
| Contract records/private attachments: Preserve employment records after departure | Administrator lifecycle API/browser offboarding regressions; HR `employeeRow`/contract reads do not filter inactive employees | PASS |
| Contract records/private attachments: Reject invalid or stale contract changes | Unit invalid PDF tests; integration missing-version `428`, invalid correction `400`; contract/material version checks | PASS |
| PC contract expiry reminders: Distinguish expiry boundaries and renewal coverage | Focused expiry probe (gap, coverage, open-ended, 30/0/-1 days) | PASS |
| PC contract expiry reminders: Use the effective term and termination date | Integration amendment/termination terms; expiry probe effective dates; expiry query excludes termination and uses latest effective term | PASS |
| Organization and administration | Administrator lifecycle API 110/110 and browser 40/40; backend 298 tests; HR/admin browser identity split | PASS |
| Account password lifecycle | Backend 298 tests; first-change edge probe; administrator lifecycle password/identity regressions | PASS |
| Admin employee identity document privacy | Administrator lifecycle API 110/110; backend tests; no full identity in projections/logs | PASS |
| Admin dedicated employee onboarding | Integration 34/34; admin browser first-HR; legacy direct create `410`; atomic failure/error tests in lifecycle regression | PASS |
| Employee name and login phone write validation | Backend 298 tests; administrator lifecycle 110/110; onboarding invalid input tests | PASS |

## Findings

None.

## Residual Risks

- Real third-party PDF viewer fill/save and flattened-scan behavior were not exercised; PDFBox round-trip tests and synthetic browser uploads cover the contract parser and UI wiring. Manual scan fallback exists.
- Browser file selection is synthetic (`DataTransfer`), not a real OS file picker.
- Concurrency evidence covers two simultaneous first-HR submissions, not sustained production load.
- The older superseded `check_apply_customer_business_and_hr.py` was not run because it targets retired contract APIs; current HR integration/browser suites supersede it.
