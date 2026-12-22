# Implementation Notes

- Change: `refine-admin-contract-workflow`
- Schema: `spec-driven`
- Store: local
- Implementation roots: `/home/rmy/桌面/panDuola`, `/home/rmy/桌面/panDuola/backend`
- Updated: 2026-12-22T21:45:00+08:00
- Implementation revision: `7b0529f` with dirty worktree (refine-admin-contract-workflow changes plus unrelated uncommitted Flutter local-backend configuration)
- Progress: 12/12 tasks complete

## Implementation Map

| Task / requirement / scenario | Code and tests | Decisions / context |
| --- | --- | --- |
| 1.1 Existing PC admin/HR/store flows | `admin/*`, `check_apply_admin_lifecycle_browser.py`, `check_apply_customer_business_hr_browser.py`, `check_apply_simplify_store_crm_final.py`, `check_web_resources.py` | Split administrator resources preserve existing DOM IDs, login, management, HR and store-import flows; current store final checks pass. |
| 1.2 Versioned editable DOCX template | `backend/src/main/resources/hr/labor-contract-v2.docx`, `backend/demo-assets/劳动合同模板.docx`, `HrContractPdfServiceTest` | Template is a real DOCX with party, term, work, probation, compensation, hours/leave, insurance/benefits, protection, other terms and signature sections plus editable field table. |
| 1.3 Unified contract parser and validation | `HrContractPdfService`, `HrContractPdfServiceTest`, `check_apply_hr_onboarding_contracts.py` | DOCX uses POI XWPF paragraphs/tables and cross-run text; legacy PDF AcroForm remains supported. Validates real PDF/ZIP/DOCX structure, size, zip entries, macros/external references and corrupted/empty files; normalizes dates and compares all recognized base/supplement fields. |
| 1.4 Migration, supplements, DOCX/PDF attachments and projection | `V58__hr_contract_docx_and_supplements.sql`, `HrService`, `DemoSeed`, `prepare_demo.py`, `HrContractPdfServiceTest`, `check_apply_hr_onboarding_contracts.py` | `hr_contract_supplements` is one-to-one with contracts, explicitly nullable for unset legacy values. Attachment content type allows PDF and DOCX. Download response uses stored media type and filename disposition. Contract list/detail expose per-contract supplements. |
| 1.5 Onboarding/new/renew preview, confirmation and atomic archive | `HrService`, `HrOnboardingService`, `HrController`, `HrOnboardingAdminController`, `check_apply_hr_onboarding_contracts.py`, `check_apply_admin_lifecycle_browser.py`, `check_apply_customer_business_hr_browser.py` | First-HR, daily HR and founder onboarding paths share matching/atomic save. Actual hire date and contract start date are independent. DOCX/PDF preview endpoints return media type and all recognized fields; server re-parses archive input and rejects mismatches. Retry/idempotency and failed onboarding atomicity covered. |
| 1.6 Per-contract terms, corrections, privacy and expiry | `HrService`, `HrController`, `HrOnboardingAdminController`, `check_apply_hr_onboarding_contracts.py`, `check_apply_customer_business_hr_browser.py` | HR-only contract reads include supplements; ordinary employee, administrator and revoked HR session are denied. Existing registration correction, amendment, termination, PDF download and expiry/reminder checks still pass. |
| 2.1 Onboarding modal ordering and DOCX UI | `admin.html`, `admin/hr.js`, `check_apply_customer_business_hr_browser.js` | Template download/upload/recognition is above employee/contract fields, with organization selection after review. Preview fills all fields, reports conflicts without overwriting, replacement clears prior recognized fields/signed confirmation, and real-service DOCX onboarding succeeds. |
| 2.2 Archive contract terms, renewal/material UI and downloads | `admin/hr.js`, `admin.html`, `check_apply_customer_business_hr_browser.js`, `check_apply_hr_onboarding_contracts.py` | Contract cards show all supplement labels with `未设置` for legacy/missing values. New contract supports DOCX/PDF preview and supplement fields; materials accept DOCX/PDF. Integration covers independent salary terms on renewal and PDF compatibility. |
| 3.1 Shared CSS/session/request extraction | `admin/admin.css`, `admin/core.js`, `admin/boot.js`, `check_apply_refine_admin_contract_resources.py`, `check_apply_admin_lifecycle_browser.py`, `check_apply_refine_admin_hr_browser.js` | CSS and shared state/API/session/message/login/logout logic split out. Real-service browser checks cover login, restricted first-login password change, logout and 401/permission expiry recovery. |
| 3.2 Responsibility-based business scripts and Maven packaging | `admin/employees.js`, `admin/organization.js`, `admin/company.js`, `admin/hr.js`, `admin/store-import.js`, `admin/boot.js`, `admin.html`, `backend/pom.xml`, `check_apply_refine_admin_contract_resources.py`, `check_web_resources.py` | Removed inline admin CSS/JS and root `crm-pc-import.js`; Maven packages `admin/**/*.css` and `admin/**/*.js`. Clean JAR and local service serve every resource byte-identically. |
| 4.1 Delivered DOCX template and filled example | `backend/demo-assets/劳动合同模板.docx`, `backend/demo-assets/劳动合同识别示例.docx`, `HrContractPdfServiceTest`, `check_apply_hr_onboarding_contracts.py`, `check_apply_customer_business_hr_browser.js` | Filled example uses synthetic verifiable employee identity, dates, salary and terms; real preview, onboarding, archive terms and DOCX download verified. |
| 4.2 Demo preparation and acceptance updates | `DemoSeed` manifest 10, `prepare_demo.py`, `check_apply_hr_onboarding_contracts.py`, `check_apply_customer_business_hr_browser.py`, `check_apply_admin_lifecycle_browser.js`, `check_apply_refine_admin_contract_resources.py`, `backend/scripts/check_apply_refine_admin_contract_resources.py` | Demo includes three contract supplement rows; current manifest repeated preparation is stable. Checks cover DOCX/PDF, atomic failures, salary privacy, contract reminders, admin modules and split resources. |

## Checks Run

| Command | Working directory / setup | Result / evidence | Run time or revision |
| --- | --- | --- | --- |
| `mvn -B -ntp -Dmaven.repo.local=.runtime/m2 test` | `backend`, MySQL not required | **305 tests passed**, 0 failures/errors | 2026-12-22 21:41 +08:00 |
| `python3 scripts/check_apply_hr_onboarding_contracts.py` | `backend`, disposable fixture DBs | **50/50 checks passed**, including V42/V48/V58 migrations, DOCX template/example, three onboarding paths, PDF compatibility, supplements, renewal salary independence, privacy/revocation, atomic failure and reminder coverage | 2026-12-22 21:39 +08:00 |
| `python3 scripts/check_apply_customer_business_hr_browser.py` | `backend`, real Chrome + real service fixture | **47/47 checks passed**, including DOCX preview conflict, changed-file invalidation, onboarding archive terms and legacy UI regression | 2026-12-22 21:40 +08:00 |
| `python3 scripts/check_apply_admin_lifecycle_browser.py` | `backend`, real Chrome + real service fixture | **44/44 checks passed**, including first-login password change, logout and admin lifecycle | 2026-12-22 21:41 +08:00 |
| `CHROME_BIN=/usr/bin/google-chrome node backend/scripts/check_apply_refine_admin_hr_browser.js` | `backend`; local `python3 -m http.server 8765` from repository root | **Passed** mocked admin browser regression: search ordering, reminder scope/cancel, expiry, organization review, save recovery | 2026-12-22 21:36 +08:00 |
| `python3 scripts/check_apply_refine_admin_contract_resources.py` | `backend`, clean JAR + real local service fixture | **36/36 checks passed**: split admin resources exist, Maven-packaged, byte-identical in clean JAR and served by real service; root import script absent | 2026-12-22 21:39 +08:00 |
| `python3 scripts/check_web_resources.py --repo .. --jar target/pandora-backend-0.1.0.jar` | `backend` | **15/15 checks passed** | 2026-12-22 21:38 +08:00 |
| `python3 scripts/check_apply_simplify_store_crm_final.py` | `backend` | **29/29 checks passed**, manifest 10 repeated preparation, store import and grants regression | 2026-12-22 21:42 +08:00 |
| `node --check admin/*.js` and `git diff --check` | repository root | Passed | 2026-12-22 21:45 +08:00 |
| `python3 scripts/check_apply_customer_business_and_hr.py` | `backend` | **Failed at stale archived business_records expectation** after `simplify-store-crm` retired synthetic business records; not current acceptance evidence | 2026-12-22 21:43 +08:00 |
| `python3 scripts/check_apply_crm_chapter5.py` | `backend` | **Failed at stale hardcoded manifest 8 expectation**; superseded by `check_apply_simplify_store_crm_final.py` | 2026-12-22 21:43 +08:00 |
| `python3 scripts/check_apply_simplify_store_crm_chapter2.py` | `backend` | **Failed at archived V54 seed compatibility**: current DemoSeed references V58 supplements by design; superseded current checks pass | 2026-12-22 21:44 +08:00 |

## Verification Reminders

- The old archived harnesses listed as failed are stale against the current schema/seed; verifier should use `check_apply_hr_onboarding_contracts.py`, `check_apply_customer_business_hr_browser.py`, `check_apply_admin_lifecycle_browser.py`, `check_apply_refine_admin_contract_resources.py`, `check_apply_refine_admin_hr_browser.js`, `check_apply_simplify_store_crm_final.py`, and `check_web_resources.py`.
- DOCX recognition intentionally targets stable labels/table cells in the delivered template; arbitrary Word layouts may leave fields blank and require manual review, as permitted by the spec.
- Word desktop manual opening of the generated DOCX files was not performed; format/recognition was verified through Apache POI and real service onboarding/download.
- `DemoSeed` manifest is now 10; old demo databases require an explicit rebuild or new isolated database. Repeated preparation preserves current data.
- Clean package is required after removing root `crm-pc-import.js`, because incremental target output can retain the old file; the clean resource check proves the current JAR is correct.
- Unrelated uncommitted Flutter local-backend changes remain outside this change and should not be mixed into its commit.
- No independent verification verdict or `verification.md` was edited by apply.
