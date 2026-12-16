# Implementation Notes

- Change: `refine-admin-hr-workflows`
- Schema: `spec-driven`
- Store: local
- Implementation root: `C:\Users\20943\Desktop\software_test_practice`
- Updated: 2026-12-16 21:20:46 +08:00
- Implementation revision: `afc51ae7` with dirty worktree (this change is uncommitted; pre-existing untracked user files remain untouched)
- Progress: 6/6 tasks complete

## Implementation Map

| Task / scenario | Code and tests | Decision |
| --- | --- | --- |
| 1.1 / reminder preview, changed list, retry, scheduler race | `ReminderConfirmation.java`, `ContractSmsService.java`, `ContractFeishuService.java`, both controllers, `V53__hr_reminder_confirmations.sql`, `ReminderConfirmationTest.java` | Five-minute, actor/company/channel/target-bound review token. Confirmation locks the company, recomputes the candidate fingerprint, then uses existing quota and channel deduplication. Replays return the original queued count. Scheduled scans keep their existing entry points. |
| 1.2 / expiry list and review feedback | `admin.html` | Expiry list precedes collapsed channel settings and records; rows open the employee file by ID. Manual buttons show candidate and eligible counts before enqueue. Feedback distinguishes queued from delivered. |
| 1.3 / out-of-order search | `admin.html`, `check_apply_refine_admin_hr_browser.js` | Filter changes immediately invalidate rows and sequence. Both success and failure check sequence, epoch and token; old row handlers recheck these values. |
| 2.1 / organization review | `admin.html`, `check_apply_refine_admin_hr_browser.js` | Summary compares stable IDs for departments, teams, placements and derived supervisors. Submit binds to a cloned draft and original version; cancellation preserves the draft. |
| 2.2 / save and refresh feedback | `admin.html`, `check_apply_refine_admin_hr_browser.js` | `reloadAll` reports success/failure. Employee and plan writes show saved-and-refreshed or saved-but-refresh-failed; retry calls reads only. |
| 2.3 / simulated regression | `ReminderConfirmationTest.java`, `ContractSmsServiceTest.java`, `ContractFeishuServiceTest.java`, `check_apply_refine_admin_hr_browser.js` | All tests use simulated channels or browser fetch responses; no real sending. |

## Checks Run

| Command | Working directory / setup | Result |
| --- | --- | --- |
| `mvn -q '-Dtest=ReminderConfirmationTest,ContractSmsServiceTest,ContractFeishuServiceTest' test` | `backend` | Passed. Covered preview without enqueue, changed target, missing/cross-account/channel/expired token, replay, scheduler race, and existing channel deduplication. |
| `mvn -q test` | `backend` | Passed (exit 0). |
| `node scripts/check_apply_refine_admin_hr_browser.js` | `backend`; `CHROME_BIN=C:\Program Files\Google\Chrome\Application\chrome.exe`; local `python -m http.server 8765` from project root | Passed. Simulated search ordering and old failures, account switch, stale row, SMS/Feishu cancellation, plan cancel/edit/review/version conflict, employee and plan refresh failures, and read-only retry. |
| `git diff --check` | Project root | Passed. |

## Verification Reminders

- Flyway V53 and the authenticated HTTP endpoints were not exercised against a live database in this apply session; verify migration and response shape in an isolated backend environment.
- Browser regression uses mocked fetch and does not send real SMS or Feishu messages. Confirm the existing scheduled scanners remain active in integration testing.
- Recheck concurrent contract edits and binding changes against review confirmation and outbox deduplication with database transactions.
