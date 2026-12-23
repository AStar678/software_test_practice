# Implementation Verification

- Change: `refine-admin-contract-workflow`
- Schema: `spec-driven`
- Verdict: PASS
- Verified at: 2026-12-23T15:33:15+08:00
- Implementation roots: `/home/rmy/桌面/panDuola`, `/home/rmy/桌面/panDuola/backend`
- Verified revision: `362870ace0e0408794a8424471104d322257b229` with uncommitted V-001 repair changes in `admin/core.js`, `admin/hr.js`, `backend/scripts/check_apply_customer_business_hr_browser.js`, `backend/scripts/check_apply_refine_admin_hr_browser.js`, and post-verification main-spec sync changes in `openspec/specs/hr-workspace/spec.md` and `openspec/specs/pandora-requirements-aligned-prototype/spec.md`; other dirty files are excluded unrelated Flutter configuration, generated audit logs and untracked `.vscode/`, `android/`, `dist/`, `audit/.../target/`

## Summary

Independent re-verification passes. The previously confirmed V-001 cleanup failure is resolved: cancel, dialog cancel/ESC, successful onboarding, logout and HR permission loss now clear onboarding preview/recognition state, sensitive entered values, file selection, signed confirmation and transient messages; stale preview responses cannot repopulate the form. The direct reproduction now prints empty name/salary fields for both cancel and logout, and the added browser regression covers all required cleanup paths.

Incremental re-verification compared the previous verification state (`c447...`, 727 files) against current inputs and found exactly four modified files: `admin/core.js`, `admin/hr.js`, and the two updated browser check scripts. All affected behavior was rechecked, followed by broader regressions. Every current check passed: strict OpenSpec validation, 305 backend tests, clean package, 50/50 HR integration checks, 48/48 HR real-browser checks, 44/44 administrator lifecycle checks, mocked administrator HR browser regression, 36/36 split-resource checks, 15/15 web-resource checks, 29/29 store/demo regression checks, and the cleanup reproduction. Prior independent evidence remains valid and was reused for unaffected backend, planning and demo areas whose inputs did not change.

After the archive-selected main-spec sync, an incremental post-sync re-verification found only the two main spec files changed (`openspec/specs/hr-workspace/spec.md`, `openspec/specs/pandora-requirements-aligned-prototype/spec.md`), both now exactly matching their delta requirements; no implementation, test or configuration inputs changed. Strict change validation and `openspec validate --specs` both pass, so the prior PASS and coverage remain valid for the updated verification basis.

Residual non-blocking risk: Word desktop manual opening was not performed; DOCX format and recognition were verified through Apache POI, unit tests, real-service preview/onboarding and download. Archived legacy harnesses remain stale against the current manifest/schema and were not used as acceptance evidence.

Next action: independent verification passed for the recorded verification basis; run `/openspec-e13-archive-change refine-admin-contract-workflow`. Relevant edits require re-verification.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| Implementation root `/home/rmy/桌面/panDuola` | HEAD `362870ace0e0408794a8424471104d322257b229` plus the four uncommitted V-001 repair files and two synced main specs listed above; snapshot of 727 tracked/non-ignored files |
| Change root `/home/rmy/桌面/panDuola/openspec/changes/refine-admin-contract-workflow` | Re-read `proposal.md`, `design.md`, `tasks.md`, both delta specs, `implementation-notes.md` and prior `verification.md` |
| State snapshot `verification-state.json` | SHA-256 `b3c91d6d6e522770e5bb62eabc43055ce871769a5a8c51ff19f25a4359b0779e`; 727 files |

Incremental comparison (`compare` saved initial state `c447529...` with repair inputs) exited 1 and reported only:
`admin/core.js`, `admin/hr.js`, `backend/scripts/check_apply_customer_business_hr_browser.js`, `backend/scripts/check_apply_refine_admin_hr_browser.js` modified; no additions/deletions. The repair re-verification before/after snapshots were identical (`27637d...`, 727 files). Post-sync comparison of `27637d...` with current inputs reported only `openspec/specs/hr-workspace/spec.md` and `openspec/specs/pandora-requirements-aligned-prototype/spec.md` modified; both match their delta requirement blocks and pass strict specs validation, so prior independent evidence was reused.

Snapshot command (run from `/home/rmy/桌面/panDuola`; same roots/exclusions as the initial baseline):

```bash
python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture \
  --root "/home/rmy/桌面/panDuola" \
  --exclude '.vscode/**' --exclude 'android/**' --exclude 'audit/**' \
  --exclude 'backend/.runtime/**' --exclude 'backend/target/**' --exclude 'dist/**' \
  --exclude 'flutter/**' --exclude 'notebooks/**' --exclude 'output/**' \
  --output /tmp/verification-post-sync.json
python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py \
  compare openspec/changes/refine-admin-contract-workflow/verification-state.json \
  /tmp/verification-post-sync.json
```

Exclusions cover unrelated Flutter configuration, runtime/build outputs, generated audit evidence and local caches; relevant code, tests, configuration, specs and planning artifacts remain covered. Incremental scope was selected because only admin onboarding/session cleanup code and their browser tests changed; broad affected-area and regression checks were still rerun. `verification-state.json` is a copy of the final script-generated snapshot.

## Apply Handoff Review

- Handoff: `openspec/changes/refine-admin-contract-workflow/implementation-notes.md`.
- Freshness: the handoff identifies the correct change and project, but still records its original implementation revision `7b0529f` with a dirty worktree; that revision note remains stale relative to HEAD `362870a` and the uncommitted V-001 repair. No apply-owned planning artifact or task checkbox was changed by verification.
- Reminder dispositions:
  - Stale archived harnesses (`check_apply_customer_business_and_hr.py`, `check_apply_crm_chapter5.py`, `check_apply_simplify_store_crm_chapter2.py`): confirmed stale against current `simplify-store-crm` schema/manifest 10; not used as acceptance evidence. Current focused checks were used.
  - DOCX recognition targets delivered template labels/table cells: confirmed by `HrContractPdfServiceTest`, delivered-example integration/browser checks and design allowance for manual filling of unrecognized fields.
  - Word desktop manual opening not performed: still unverified; retained as residual risk above. Apache POI plus real-service tests verify structure, fields and recognition, not Word rendering.
  - Manifest 10 and old demo databases: confirmed by `DemoSeed`, `prepare_demo.py`, 29/29 store regression and targeted repeat/marker/old-manifest rejection evidence (inputs unchanged; prior independent evidence reused). Current-manifest repeat preparation preserves edits and grants.
  - Clean package after removing `crm-pc-import.js`: reconfirmed after the V-001 repair by `mvn clean package -DskipTests`, 36/36 resource and 15/15 web-resource checks against the rebuilt JAR.
  - Unrelated Flutter local-backend changes: confirmed present and excluded from snapshots; not attributed to this change.

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec validate "refine-admin-contract-workflow" --type change --strict --json --no-interactive` | PASS | `valid: true`; structural validation only; re-run after main-spec sync |
| `openspec validate --specs --json --strict --no-interactive` | PASS | 4/4 specs valid; only informational long-requirement notices |
| Snapshot compare saved state vs. repair inputs | Changed (expected) | Only the four V-001 repair inputs modified; no scope/root changes |
| Snapshot compare post-sync inputs vs. repaired state | Changed (expected) | Only the two main specs synced from delta specs; no implementation/test changes |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 test` | PASS | 305 tests, 0 failures/errors |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 clean package -DskipTests` | PASS | Clean JAR rebuilt with V-001 repair |
| `python3 scripts/check_apply_hr_onboarding_contracts.py` | PASS | 50/50; onboarding paths, DOCX/PDF, terms, privacy/revocation, atomic failures/retry |
| `python3 scripts/check_apply_customer_business_hr_browser.py` | PASS | 48/48 real Chrome/service; includes new successful-onboarding cleanup assertion |
| `python3 scripts/check_apply_admin_lifecycle_browser.py` | PASS | 44/44 real Chrome/service; first-login password change, onboarding gating, lifecycle |
| `CHROME_BIN=/usr/bin/google-chrome HR_BROWSER_URL=http://127.0.0.1:8765/admin.html node scripts/check_apply_refine_admin_hr_browser.js` | PASS | Mocked administrator HR browser regression plus onboarding cleanup: cancel, dialog cancel, pending preview, logout, HR 403, success |
| Direct cleanup reproduction (`/tmp/check-cleanup.js` against static `admin.html`) | PASS | `CANCEL {"name":"","salary":"","open":false}`; `LOGOUT {"name":"","salary":"","open":false}` |
| `python3 scripts/check_apply_refine_admin_contract_resources.py` | PASS | 36/36 after clean package; split resources packaged byte-identically and served by real service |
| `python3 scripts/check_web_resources.py --repo .. --jar target/pandora-backend-0.1.0.jar` | PASS | 15/15; web resource graph, Maven resource list and packaged JAR integrity |
| `python3 scripts/check_apply_simplify_store_crm_final.py` | PASS | 29/29; manifest 10, repeated preparation counts, store import and grant regression |
| Targeted repeat-preparation check (`/tmp/opencode/verify_demo_repeat.py`) | PASS (reused) | Prior independent evidence; `prepare_demo.py`/`DemoSeed` inputs unchanged; manifest 10 preserves edited name/salary/grants and rejects wrong marker/old manifest |
| `git status --short` / diff inspection | Observation | Four V-001 repair files uncommitted; unrelated Flutter/audit/untracked files excluded and untouched by verification |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| `hr-workspace` / Import a labor contract during onboarding: versioned editable DOCX template, required clauses, template download, recognized employee/contract/supplement fields, independent hire/start dates and organization selection | `HrContractPdfServiceTest` template/example/cross-run/date tests; 50/50 integration migration/template/onboarding checks; 48/48 browser ordering/prefill/onboarding checks; code inspection of `HrContractPdfService`, `HrOnboardingService`, `admin/hr.js`, `admin.html` | PASS |
| Same requirement: manual review and confirmation, manual entry for unrecognized fields, DOCX default plus signed-scan PDF flow, same validation, mismatch/conflict reporting, replacement invalidates preview, damaged/oversized/format rejection, no writes on preview/cancel, preview data excluded from directories/logs/errors/cache | 305 unit tests including invalid/oversized/unsafe files and mismatch matching; 50/50 integration atomic-failure/privacy/error checks; 48/48 browser conflict/change checks; code inspection of preview endpoints, error handling and `ModuleWrites` replay responses | PASS |
| Same requirement: `取消、退出、失权或成功后 SHALL 清除办理页面中的预览和录入数据` | Spec line 7; direct reproduction now returns empty fields/closed dialog for cancel and logout; code inspection of `resetOnboardingForm`/`closeOnboarding` (`admin/hr.js:113-126`), preview sequence guards (`169-188`, `247-252`), cancel/ESC/success hooks (`227`, `240-241`), logout hook (`admin/core.js:387`), multipart 401/HR-403 exit (`admin/hr.js:79-88`); mocked browser regression covers cancel, ESC, stale pending preview, logout, HR 403 and success; real browser 48/48 verifies successful onboarding cleanup | PASS — V-001 verified-resolved |
| Scenario: Prefill and review a supported contract | 50/50 delivered DOCX onboarding/date/supplement checks; 48/48 browser DOCX prefill/archive checks | PASS |
| Scenario: Complete onboarding with a signed scan | 50/50 PDF onboarding/download/validation checks; 48/48 browser PDF-compatible flow and missing-confirmation rejection; code inspection of manual PDF confirmation path | PASS |
| Scenario: Handle mismatches, invalid documents and cancelled previews | Unit invalid/unsafe-file tests; 50/50 integration failed-DOCX no-partial-write and mismatch checks; 48/48 browser conflict/file-replacement/no-new-write checks; V-001 cleanup now verified-resolved | PASS |
| Scenario: Recognize compensation and review before choosing an organization | 48/48 browser top-of-dialog ordering, DOCX recognition, conflict and onboarding checks; 50/50 integration stored terms/archive readback | PASS |
| `hr-workspace` / Authorized contract records and private attachments: multiple contracts/renewals, date rules, renewal relationship/cycle rules, signed DOCX/PDF atomic archive, multiple supported materials, HR view/download, per-contract supplementary terms and explicit unset display, legacy PDF retention | 50/50 integration migration/term/renewal/retention/privacy checks; 48/48 browser archive/new-contract/legacy-unset checks; `HrContractPdfServiceTest` and `ContractSmsServiceTest` | PASS |
| Same requirement: retain archived bytes, reasoned registration correction, amendment archive, misupload correction, incomplete legacy completion, departure history, unchanged offboarding handoff, concurrent/stale/duplicate safety | 50/50 integration correction/amendment/termination/missing-signature/stale checks; 44/44 lifecycle offboarding checks; 48/48 browser correction/amendment checks; existing versioned/ModuleWrites code paths | PASS |
| Same requirement: actual DOCX/PDF/size validation, exact filename/media-type download, per-request identity/company/contract authorization, sensitive data kept out of logs/audit/notifications/errors/idempotency caches | 305 unit tests for invalid/oversized/unsafe/mismatch files; 50/50 integration download headers and admin/ordinary/revoked denials; 48/48 privacy checks; code inspection of `HrService`, controllers and `ModuleWrites` | PASS |
| Scenario: Preserve previous contract and downloadable material on renewal | 50/50 integration original/renewal independent salary terms, attachments and cross-company/admin/revoked download denial | PASS |
| Scenario: Correct a record and archive contractual changes | 50/50 integration registration correction, amendment, termination and original-material retention; 48/48 browser correction/amendment archive view | PASS |
| Scenario: Preserve employment records after departure | 44/44 lifecycle offboarding checks; 50/50 integration termination-material and preserved-contract checks | PASS |
| Scenario: Reject invalid or stale contract changes | 305 unit file-validation tests; 50/50 integration stale/missing-signature/invalid-period/cross-employee checks; 48/48 browser no-orphan-file behavior | PASS |
| Scenario: Preserve separate contract terms and privacy | 50/50 integration separate salary/renewal/privacy/expiry checks; 48/48 browser contract archive/privacy checks; `ContractSmsServiceTest` effective-term reminder checks | PASS |
| `hr-workspace` / Synthetic HR demonstrations only: synthetic accounts/contracts/example DOCX covering expiry states/renewal/open-ended contracts, HR department/minister access, delivered template/example, real onboarding/archive validation, no ordinary startup/upgrade injection | `DemoSeed` manifest 10; 29/29 store regression (synthetic HR counts, employee logins, store/CRM regression, ordinary empty DB no injection); 50/50 integration delivered example and template; unit tests | PASS |
| Same requirement: explicit target/marker guards, supported current manifest, actual manifest output, repeat preparation preserves accounts/HR grants/edits, old or mismatched databases rejected | Targeted repeat check (reused prior independent evidence; inputs unchanged): manifest 10 and equal counts, edited employee name and salary preserved, active grants preserved, wrong marker and manifest 9 rejected; 29/29 store repeat check; code inspection of `prepare_demo.py` and `DemoSeed` | PASS |
| Scenario: Prepare an isolated HR demonstration | Targeted reusable-DB check and 29/29 store repeat checks; synthetics and role access confirmed | PASS |
| Scenario: Protect older and ordinary databases | 29/29 ordinary startup check; targeted marker/old-manifest rejection; `prepare_demo.py`/`DemoSeed` identity validation | PASS |
| `pandora-requirements-aligned-prototype` / Admin dedicated employee onboarding: independent HR onboarding collects required profile/placement/contract/signed file, DOCX top entry before placement, atomic account/placement/contract/attachment save, reuses phone/ID/password rules, retires old direct create path, organization adjustment cannot create employees | 50/50 integration three onboarding paths, old path 410, grant/privacy/atomicity checks; 44/44 lifecycle onboarding and organization-adjustment checks; 48/48 browser onboarding ordering and archive checks | PASS |
| Same requirement: authorized HR daily onboarding; administrator restricted to first HR or founder initialization; founder company-level only; grants remain administrator-controlled | 50/50 integration first-HR/founder/daily-HR, gate closing and no-grant-for-founder checks; 44/44 lifecycle first-HR and restricted password-first-login checks; 48/48 HR-only workspace checks | PASS |
| Same requirement: reuse placement/head/position/version/password validation; employee/team/department-head placement rules; structural conflicts route to organization adjustment without overwriting heads or partial writes | 50/50 integration validation/atomic-failure checks; 44/44 lifecycle organization-adjustment/head-successor/offboarding checks; code inspection of onboarding service/placement validation | PASS |
| Same requirement: failure leaves no account/placement/password/contract/attachment/grant; success shows one-time password and immediate readback; concurrency/duplicate phone/ID/version safety; idempotent retry does not duplicate or re-show password | 50/50 integration duplicate/failed-DOCX no-partial, password response, retry/idempotency and readback checks; 44/44 lifecycle one-time password/first-login readback checks; 48/48 browser duplicate/failed-save checks | PASS |
| Scenario: Create an employee directly from the employee page | 50/50 integration daily HR onboarding; 48/48 browser employee-page DOCX onboarding and readback; 44/44 lifecycle first-HR onboarding | PASS |
| Scenario: Gate administrator onboarding and retire the old create path | 50/50 integration first-HR gate, founder and old-path 410; 44/44 lifecycle admin entry closing/restricted login | PASS |
| Scenario: Route structural conflicts to organization adjustment | 44/44 lifecycle organization-adjustment and successor checks; 50/50 integration placement/structural validation; code inspection of onboarding error mapping | PASS |
| Scenario: Fail onboarding atomically | 50/50 integration duplicate phone/ID, invalid signed file and failed-DOCX no-partial checks; code inspection of transactional onboarding/ModuleWrites | PASS |
| Proposal / design promised work: versioned DOCX parser with cross-run/date/amount support and legacy PDF compatibility; admin CSS/JS split preserving entry, DOM IDs, accessibility labels, login/first-login password/logout/permission-expiry behavior; Maven/JAR serving | 305 unit tests including parser cross-run/date/legacy PDF; 44/44 lifecycle; 48/48 browser; 36/36 clean-JAR resource checks; 15/15 web-resource checks; V-001 cleanup verified-resolved | PASS |

## Findings

### V-001: Onboarding preview and entered data remain after cancel, logout/permission loss, and success

- Category: implementation
- Severity: high
- Requirement: `openspec/changes/refine-admin-contract-workflow/specs/hr-workspace/spec.md:7` — “取消、退出、失权或成功后 SHALL 清除办理页面中的预览和录入数据。” Also design constraint `design.md:29` (保留登录/退出时清理行为).
- Evidence: `admin/hr.js:127-131` resets fields/preview only when opening the dialog; successful submission only calls `$('onboardingDialog').close()` at `admin/hr.js:204-205`; cancel only closes at `admin/hr.js:217`. A 401 or HR-purpose 403 calls `exitAdminSession` and `logout()` at `admin/core.js:28-38`; `logout()` closes dialogs and clears many views at `admin/core.js:378-392` but does not clear `o*` fields, `oContractFile`, `oContractSigned`, `state.onboardingPreview` or onboarding error/status text. Browser reproduction with `/tmp/check-cleanup.js`:
  - `CANCEL {"name":"敏感姓名","salary":"保密薪资","open":false}`
  - `LOGOUT {"name":"敏感姓名","salary":"保密薪资","open":false}`
- Expected: Cancelling (button or dialog close/ESC), successful onboarding, logout and loss of HR access clear all onboarding preview/recognition state, sensitive entered fields, organization/contract/supplement inputs, file selection, signed confirmation and transient status/error text. Failed submission may retain entered data only for explicit retry behavior.
- Actual: Cancel and logout leave employee name and confidential salary values in the closed dialog DOM; success and 403-triggered permission loss use the same unclearing close/logout paths, so preview and file/entry data remain in the page state. A late preview response also has no cancellation guard and can repopulate fields after the dialog is closed.
- Repair guidance: Introduce and invoke one onboarding reset routine on cancel, dialog cancel/close, successful submit, logout and permission-loss session exit. It should clear DOM inputs, file input, signed checkbox, preview/recognition state and transient messages while preserving the existing submit-error retry retention. Invalidate or ignore pending preview responses after close/reset so stale responses cannot refill the form.
- Acceptance checks: Rerun the cleanup browser reproduction for cancel and logout and verify all sensitive fields/empty file/signed false/preview state cleared with dialog closed; perform equivalent checks for successful submission and an HR-access-revoked 403/logout path; verify a pending preview canceled before completion does not repopulate the dialog; rerun HR integration 50, HR browser 47, admin lifecycle 44, resources 36, web resources 15, and backend unit tests.
- Repair status: verified-resolved
- Repair notes: Changed `admin/hr.js` to add `resetOnboardingForm()`/`closeOnboarding()` clearing all onboarding fields, organization/contract/supplement inputs, file selection, signed state, preview state, errors/status and pending preview sequence; invoked on open reset, cancel/ESC, successful submit and stale preview guards; `multipartPost` now follows core 401/HR-403 session exit. Changed `admin/core.js` `logout()` to invoke the onboarding reset. Added regression coverage in `backend/scripts/check_apply_customer_business_hr_browser.js` (successful-onboarding cleanup; now 48/48) and `backend/scripts/check_apply_refine_admin_hr_browser.js` (cancel, dialog cancel, pending preview, logout, HR 403 preview, success cleanup; passed). Verified direct reproduction now outputs `CANCEL {"name":"","salary":"","open":false}` and `LOGOUT {"name":"","salary":"","open":false}`. Passed: `mvn test` 305; clean package; HR integration 50/50; HR browser 48/48; admin lifecycle 44/44; split resources 36/36; web resources 15/15; store final 29/29; `node --check`.
- Reverification notes: Independently rechecked after repair: snapshot compare identified only the four repair inputs changed; direct reproduction outputs empty fields and closed dialog for cancel/logout; mocked browser regression passes cancel, dialog cancel, stale pending preview, logout, HR 403 and successful submit cleanup; real-service browser passes 48/48 including successful onboarding cleanup; HR integration 50/50, lifecycle 44/44, resources 36/36, web 15/15, store 29/29, backend tests 305/305 and strict validation all pass. Marked verified-resolved.
