# Implementation Notes

- Change: integrate-hr-onboarding-contracts
- Schema: spec-driven
- Store: local (no registered OpenSpec store)
- Implementation roots: `/home/rmy/桌面/panDuola`, `/home/rmy/桌面/panDuola/backend`
- Updated: 2026-12-13T11:18:11+08:00
- Implementation revision: `4f308af`; dirty worktree (implementation, updated acceptance scripts/evidence, plus unrelated `flutter/.vscode/launch.json` and untracked `.vscode/`)
- Progress: 12/12 tasks complete

## Implementation Map

| Task / requirement / scenario | Code and tests | Decisions / context |
| ----------------------------- | -------------- | ------------------- |
| 1.1 contract materials/history/effective-term migration | `backend/src/main/resources/db/migration/V49__hr_contract_onboarding_and_materials.sql`, `V50__hr_contract_actor_principal_foreign_keys.sql`; `backend/scripts/check_apply_hr_onboarding_contracts.py` | Current merged tree already had V43–V48. New migrations are V49/V50. Existing attachments become `legacy_attachment` and are never inferred signed. V50 allows administrator-created onboarding contracts (creator FK now principals). Empty, V42, and V48 migration paths tested. |
| 1.2 fillable PDF template | `backend/src/main/resources/hr/labor-contract-v1.pdf`, `backend/src/main/java/cn/pandora/hr/HrContractPdfService.java`, `backend/src/test/java/cn/pandora/hr/HrContractPdfServiceTest.java` | Versioned AcroForm PDF with Chinese body text, fixed/open term fields, signing area, and eight stable field names. PDFBox dependency added to `backend/pom.xml`. |
| 1.3 preview, file validation, field reconciliation | `HrContractPdfService`, `HrController` preview/onboarding endpoints, `HrOnboardingService` | Preview reads only form structure/values and never persists. Submission re-reads the file, compares recognized fields, requires signed confirmation, and rejects non-PDF/oversized/corrupt files. |
| 2.1 transactional onboarding | `backend/src/main/java/cn/pandora/hr/HrOnboardingService.java`, `HrController`, `ModuleWrites`, `OrganizationService` | One module-versioned write creates employee, placement, signed contract, attachment and term; organization plan remains the outer atomic structural writer. Initial password is a one-time response and is not stored in the idempotency cache. |
| 2.2 first HR and founder initialization | `backend/src/main/java/cn/pandora/hr/HrOnboardingAdminController.java`, `HrAccessService.hasEffectiveHr`, `admin.html` | Admin can create first HR (employee + contract + grant atomically) or initialize a founder when no founder/employees exist. Existing employees remain grantable through `/api/v1/admin/hr-access`. |
| 2.3 entry permissions, stale/revoked access, sensitive data | Existing `AuthFilter` HR/admin split, `HrOnboardingAdminController`, `ModuleWrites`, `HrService` audit paths | Old `POST /api/v1/admin/employees` now returns 410. Admin cannot access HR contract reads/downloads. HR access revocation changes the module version and invalidates cached response/HMAC replay. Responses/audit avoid full IDs, phones, PDF bytes and initial passwords beyond the one-time field. |
| 3.1 signed contract, correction, replacement materials | `HrService.createContractInternal`, `correctContract`, `addMaterial`, `insertAttachment`; `HrController` | New contracts/renewals require a signed PDF. Corrections require a reason and preserve before/after event history. Replacement materials retain old bytes and link the superseded attachment. |
| 3.2 amendments, termination, effective expiry | `hr_contract_terms`, `hr_contract_events`, `HrService.expiring`, archive UI | Effective-term rows are selected by company date, so future amendments do not change current expiry early. Termination rows exclude contracts from expiry. Original signed materials remain downloadable. |
| 4.1 admin onboarding UI | `admin.html` onboarding dialog, template download, preview, contract fields, mode selection | HR uses daily onboarding; admin sees first-HR/founder modes when eligible. File changes clear preview state; cancel/close discards input. Browser coverage includes first-HR creation, initial password display, and first-HR entry closing after HR exists. |
| 4.2 HR contract archive UI | `admin.html` `renderHrContracts`, correction/material dialogs, expiry table | Shows materials, history, effective terms, downloads, correction and material actions. Browser coverage includes registration correction, amendment material, expiry rendering, employee switching, and late-response protection. |
| 5.1 lifecycle/browser/demo regression | Updated `check_apply_admin_employee_lifecycle.py`, `check_apply_admin_lifecycle_browser.js/.py`, `check_apply_customer_business_hr_browser.js/.py`; `DemoSeed.MANIFEST=6`; `prepare_demo.py` manifest 6 | Lifecycle tests now use the HR onboarding endpoint and synthetic PDFs. Demo seed includes `hr_contract_terms` and signed material types. |
| 5.2 merged-tree migration/CRM regression | Migration tests in `check_apply_hr_onboarding_contracts.py`; `check_apply_crm_chapter3.py`, `check_apply_crm_chapter5.py`; full backend test suite | The current tree already contains CRM; 5.2 is executed as a merged-tree regression, not a branch merge. |

## Checks Run

| Command | Working directory / setup | Result / evidence | Run time or revision |
| ------- | ------------------------- | ----------------- | -------------------- |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 test` | `backend`; project MySQL running | **298 tests passed, 0 failed, 0 skipped** | 2026-12-13 11:15 +08:00, `4f308af` dirty |
| `python3 scripts/check_apply_hr_onboarding_contracts.py` | `backend`; disposable MySQL fixtures; ports 18197/18198 | **34 checks passed**; report `audit/integrate-hr-onboarding-contracts/integration.json` | 2026-12-13 11:06 +08:00 |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_customer_business_hr_browser.py` | `backend`; disposable DB port 18192; real Chrome | **39 checks passed**; report `audit/add-customer-business-and-hr-workspaces/hr-browser.json` | 2026-12-13 11:14 +08:00 |
| `python3 scripts/check_apply_admin_employee_lifecycle.py` | `backend`; disposable DB; V48→V50 restart | **110 checks passed**; report `audit/refactor-pandora-organization-and-workflows/admin-employee-lifecycle.json` | 2026-12-13 11:15 +08:00 |
| `CHROME_BIN=/usr/bin/google-chrome python3 scripts/check_apply_admin_lifecycle_browser.py` | `backend`; disposable DB port 18191; real Chrome | **40 checks passed**; report `audit/refactor-pandora-organization-and-workflows/admin-employee-lifecycle-browser.json` | 2026-12-13 11:15 +08:00 |
| `python3 scripts/check_apply_crm_chapter3.py` | `backend`; disposable CRM/Excel fixture | **126 PASS lines**, no FAIL; evidence under `audit/refactor-customer-management-crm/` | 2026-12-13 11:16 +08:00 |
| `python3 scripts/check_apply_crm_chapter5.py` | `backend`; disposable demo DB port 18245 | **19/19 chapter-5 checks passed**, manifest 6 repeat and CRM smoke | 2026-12-13 11:15 +08:00 |
| `./scripts/start-demo.sh` | `backend`; local `pandora_demo` rebuild | manifest **6**, migration V50, backend health `UP` | 2026-12-13 11:17 +08:00 |
| `mvn -B -ntp -DskipTests -Dmaven.repo.local=.runtime/m2 package` | `backend` | packaged JAR built successfully | 2026-12-13 11:17 +08:00 |

## Verification Reminders

- PDF field parsing/appearance is covered with PDFBox and synthetic browser files. Real third-party PDF viewers, flattened scans and OS file-picker behavior were not exhaustively exercised; use the template download plus manual scan path as the fallback.
- Browser tests set file inputs through `DataTransfer` with a small synthetic PDF. They verify UI wiring but not a real user selecting a file from the desktop picker.
- Existing uploaded attachments from V42 are classified as `legacy_attachment`; they are not automatically treated as signed. HR must add a signed material or complete a correction path before relying on them as signed originals.
- The old `POST /api/v1/admin/employees` create path is intentionally retired (`410`). External/admin scripts still calling it must move to `/api/v1/hr/onboarding` or the admin first-HR/founder endpoints.
- The older `backend/scripts/check_apply_customer_business_and_hr.py` still targets the retired attachment/create API and was not part of this run; the current HR integration/browser scripts supersede that coverage. Do not treat its stale assertions as current product behavior.
- `HrService` retains unused legacy JSON contract methods for compatibility of internal callers; only the new multipart routes are exposed. A later cleanup could remove them.
- Migration V50 changes contract creator FKs to `principals`; this is required for administrator-created first-HR contracts. Verify both employee and administrator actors when reviewing the migration.
- Local demo was rebuilt after tests; the running demo now uses manifest 6 and V50. Untracked test evidence and unrelated `flutter/.vscode/launch.json`/`.vscode/` remain in the dirty worktree.
- No verification report or verdict was edited by this apply handoff. Independent verification is still required before archive.
