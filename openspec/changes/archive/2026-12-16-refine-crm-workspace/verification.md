# Implementation Verification

- Change: `refine-crm-workspace`
- Schema: `spec-driven`
- Verdict: PASS
- Verified at: 2026-12-16T20:33:38+08:00
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice` (backend, Flutter and Web)
- Verified revision: `892a6df9ba8f6bc42f26cd4b50937535c5003132`, with tracked edits and untracked implementation files

## Summary

All six findings are verified resolved. The Flutter regression confirms a mounted phone-only search withdraws the stale match after revocation, preserves the query and rejects a delayed response. The synchronized main spec matches the verified delta and preserves the other requirements. OpenSpec validation passed after synchronization. Previously verified backend and Flutter results still apply. Android and Chrome interactions were assessed through the existing widget, API and source evidence. No interactive walkthrough was performed.

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| [Proposal](proposal.md), [design](design.md), [tasks](tasks.md), [delta spec](specs/customer-business-workspace/spec.md) | All current apply-context files read. Eight completed tasks treated as implementation claims. |
| `openspec/specs/customer-business-workspace/spec.md`, `openspec/config.yaml`, change metadata and repository verification commands | Read as compatibility and project context. |
| Repository root, shared by implementation and planning | Git-tracked and non-ignored untracked inputs, 1,301 files. Full content inventory in [verification-state.json](verification-state.json). |

`verification-state.json` SHA-256 is `7976067affbe96fb9a271f3c67949e08859b0a57677e184a926c426e945854ca`. The previous snapshot hash `6b9c940c2f4695427551aa3038b1b89a0a00556456071742b4d807f92a3bcc97` matched the report and the checkout before synchronization. The incremental comparison returned 1 and identified only `openspec/specs/customer-business-workspace/spec.md` as modified. Its five modified requirements match the independently verified delta, including the original and newly added scenarios. The Purpose, other three requirements, implementation, tests, dependencies and controlling change artifacts matched the prior verification basis. Previously run Maven, live API, workbook import, Flutter and Web route checks remain applicable. The before and after re-verification snapshots matched with exit 0.

```sh
snapshot=.agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py
python3 "$snapshot" capture --root "$PWD" --exclude 'audit/**' --exclude 'output/**' \
  --exclude 'backend/target/**' --exclude 'backend/.runtime/**' \
  --exclude 'flutter/.dart_tool/**' --exclude 'flutter/build/**' \
  --exclude '**/__pycache__/**' --output "$SNAPSHOT"
python3 "$snapshot" compare "$CHANGE_ROOT/verification-state.json" "$BEFORE"
python3 "$snapshot" compare "$BEFORE" "$AFTER"
```

The explicit exclusions cover generated evidence, outputs and runtime caches. The snapshot script automatically excludes workflow reports, state and handoffs. The prior implementation re-verification exercised the checked-in search regression.

## Apply Handoff Review

[Implementation notes](implementation-notes.md) identify the correct change, checkout and Git commit. The handoff predates the repairs and its test counts are stale. It supplies initial scope and setup. The search repair was checked against the code and Flutter results in the prior implementation re-verification. Prior findings retain their independent evidence.

| Reminder | Disposition |
| --- | --- |
| Rebuild the JAR and avoid the old service on 8080 | Previously confirmed against a freshly packaged JAR in isolated services on ports 18245–18247. Backend inputs matched that verification basis. The existing manifest-7 runtime remains outside this basis. |
| Use the expanded fixtures from the refinement acceptance script | Prior independent runs used disposable demo and ordinary upgrade databases and checked active, completed, draft, deleted, cross-company and name-coverage cases. Fixtures and backend inputs matched. |
| Keep old link grants out of CRM management and retain ordinary task compatibility | Live checks confirm management isolation and both ordinary-task reference scopes. See V-002. |
| Compare Flutter filtering with backend summary and field rules | Source, contact-detail and follow-up filtering, known list name expiry and late responses passed their checks. The current phone-only search regression confirms revocation withdraws the match and rejects the late reply. See V-006. |
| Inspect retired routes and service-need compatibility | Current routes omit the legacy record list, CRM report, Flutter import and templates. The legacy employee Web has no CRM navigation. Historical `service_need` survived a rejected edit and remains outside current CRM projection and grant fields. |
| Independently refresh the live checks | The prior live checks captured the current backend input basis. The prior implementation re-verification reran the affected Flutter checks. The current check confirmed the synchronized specification preserves their acceptance basis. |

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec status --change refine-crm-workspace --json` and `openspec instructions apply --change refine-crm-workspace --json` | Complete | Repo-local `spec-driven` change. All apply artifacts present. |
| `openspec validate --specs` and `openspec validate refine-crm-workspace --type change --strict --json --no-interactive` | Pass | Four main specifications and the selected change passed after synchronization. Verified the merged requirements against the delta and confirmed the untouched requirements were preserved. |
| `flutter test --no-pub --reporter expanded test/features/crm_workspace_test.dart` | Reused pass | 38 routing and widget checks, including phone-search revocation with a delayed response, name expiry, dependent grant removal and independent phone/email grants. |
| `mvn -o -B -ntp -Dmaven.repo.local=.runtime/m2 test package` in `backend` | Reused pass | 304 tests, zero failures or errors. The prior run rebuilt the packaged JAR. |
| `python3 scripts/check_apply_crm_chapter5.py` in `backend` | Reused pass | 96 checks, including real workbook import and conflicts, scoped source history and follow-ups. |
| `python3 scripts/check_apply_refine_crm_workspace.py` in `backend` | Reused pass | 92 checks against the packaged backend, including authorized search and denial of fresh unauthorized search requests. |
| Prior supplemental live authorization probes | Reused | Seven-day field-only read, independent administrator and employee boundaries, stale write replay rejection, legacy note writes, scoped follow-up append and cross-team task publication. These checked behavior outside the Flutter repair on the same backend inputs. |
| `dart analyze` and `flutter test --no-pub --reporter expanded test/core test/features test/widget_test.dart` in `flutter` | Reused pass | No analysis issues. All 375 unit and widget tests passed. Flutter and Dart checks used the installed SDK cache with authorization. |
| `git diff --check` and snapshot comparison | Pass | No whitespace errors in the tracked diff. No changes to inventoried source inputs during verification. |

## Requirement Coverage

Scenario names refer to the [delta specification](specs/customer-business-workspace/spec.md). Source paths below are repository-relative.

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Independent workspace / Enter only the new workspace from Me | `destination_pages.dart` exposes one entry from the profile. Live founder, explicitly authorized, report-only and ungranted sessions exercised summary visibility. Independent administrator got 200 on PC import sources and 403 on customer list and grant mutation. Inspected PC and employee Web menus and Flutter route registration. The CRM route test confirms retired report and ordinary statistics routing. | Pass |
| Independent workspace / Invalidate a mounted workspace on revocation | CRM widget tests exercise expiry, delayed task/customer responses, partial source revocation, account change and failed summary checks for the named surfaces. Live source revoke removes the field in the same session, and unauthorized details and follow-up replay are denied. Widget cases verify known name expiry removes the affected row while the summary remains pending and contact-field revocation withdraws the prior search match while preserving name access. Late responses cannot restore either row. | Pass |
| Independent workspace / Search only by currently authorized fields | Refinement live tests confirm a fresh contact-phone query excludes an unauthorized match. The current Flutter phone-only search test verifies the match disappears when permission polling detects revocation, the query stays in place, the stale response cannot restore the match and clearing the query restores browsing. | Pass |
| Independent workspace / 按名称权判断活跃 | `CrmService.customers` filters current published same-company task versions ahead of counting and paging. The refinement live suite checked completed, deleted and draft-only tasks, another company, overdue/unassigned, search and pagination, and a name-only user who got no task details. Flutter test observes one customer-list request path with the server filter and no per-customer task calls. | Pass |
| Profiles and records / Review several sources and continue a follow-up | CRM widget tests exercise section order, contact switching, one task preview, source ordinals, vertical records and completed tasks beyond 200 rows. Chapter 5 confirms multiple source records, membership history and completed tasks through live APIs. | Pass |
| Profiles and records / Model a salon involving multiple companies | Chapter 5 grants only salon title and date for one customer of a shared record and verifies the exact projection, then revokes date in the same session. `CrmService.projectSources` scopes history by company and customer. Flutter uses only visible, customer-relative ordinals, with no other-customer navigation on the record. | Pass |
| Profiles and records / Choose business staff across teams | The customer page passes `customerId` into the ordinary task form, which uses its normal candidate picker, selected assignees and create payload. A live supplemental test used two name searches for staff in separate teams and got HTTP 201 with exactly one current published version linked to Qinghe. | Pass with route and picker source review plus live publish |
| Profiles and records / 名称和日志授权 | CRM widget test verifies the 林舟 name plus read-log view with an empty log. Refinement live suite independently confirms absent type, time, sources, tasks and ungranted metadata in minimal projections. | Pass |
| Profiles and records / Field projection, history, and ordinary-task compatibility | Refinement proves separate kind/creation grants, allowed null values and preservation of historical service need. Chapter 5 checks source history, and CRM widget tests verify company-time display and dedicated read-only task detail. Two new Flutter cases confirm the populated phone and allowed empty email render with the type withheld. | Pass |
| Permissions / See one field for seven days | Supplemental requests granted a seven-day name and paid-amount pair, verified field-only detail and an empty search for a different customer, combined employee/customer filters and removed the field in the same session. Grant wizard and timestamp widget tests cover selection and time controls. | Pass |
| Permissions / Deny delegation and stale replay | Live probes denied an employee's ordinary task customer link and an independent administrator's CRM list and grant write. A follow-up retry with the original idempotency key returned 403 after revoke, with one persisted row. Profile write denial passed for Socrates and the historical note fixture. | Pass |
| Permissions / Require read plus edit on the same field | Supplemental fixture retained an old `source/store/member_note/update` grant, issued a matching current read grant and read the field. Modify and clear both returned 403. Subsequent read matched the original value. | Pass |
| Permissions / Grant one customer without changing the organization role | Live limited-employee search excluded the outside customer. Grant writes touch the grant, audit and authorization version, with no organization-placement mutation. Ordinary task access remains independently resolved. Live regression checks preserve both legacy reference scopes. | Pass |
| Permissions / Do not combine a broad read scope with a narrow write grant | Supplemental test used company-wide name and log read plus a selected-customer append grant. Selected append returned 200, outside append 403, and existing entry modification 404. No denied body was stored. | Pass |
| Permissions / 名称权覆盖不足 | Flutter refuses the uncovered selection. Refinement live checks confirm finite coverage rules, case of a disjoint interval, atomic rollback, valid explicit batch, and denial after name revoke. Both immediately effective batch orders commit the pair with identical start times. | Pass |
| Permissions / Grant catalogue, eligibility, audit and legacy links | Founder and employee bounds in `CrmPermissions`, active principal checks and change audit writes reviewed. Refinement confirms both legacy scopes keep permitted ordinary-task customer references and deny CRM reads without separate authority. Dependent grants are active only while adequate name coverage remains. | Pass |
| Synthetic demonstrations / Demonstrate different examples using the same workflow | Chapter 5 performs workbook preview/confirmation, matching, source read-back and authored follow-up on manifest 8. The refinement suite ran normal V51 to V52 without synthetic customer, employee, administrator, grants or identity data. Fixture APIs run locally. | Pass |
| Synthetic demonstrations / 验证演示授权 | Refinement verified that Socrates has the two explicit Qinghe grants, successfully reads the linked task and gets 403 on customer edit. | Pass |
| Localized interface / Read fields and resolve a match without technical identifiers | Flutter widgets assert source ordinal labels, localized categories and time. Chapter 5 verifies import field labels, name-based conflict candidates and source read-back. Reviewed `admin.html` and `crm-pc-import.js` for user-facing candidate names and contact disambiguation with IDs carried as selection values. | Pass for tested API/widget behavior and the inspected rendering path. Browser interaction remains unverified. |
| Localized interface / 持续查看及编辑 | Widget tests cover repeated polls, mounted sources, maintained draft and choices, account switch and retry. Local filtering clears revoked source fields while retaining allowed elements. The dashboard layout and server-filter requests are covered. Known name expiry drops the affected cached row and tap target. | Pass for source, edit and list name expiry |

## Findings

### V-006: Mounted contact search keeps matches after field permission revocation

- Category: implementation
- Severity: medium
- Requirement: Independent Flutter customer and business workspace. Searching by contact information and retaining displayed results must respect current permissions.
- Repair status: verified-resolved
- Repair notes: Updated `crm_providers.dart` and `crm_workspace_page.dart` to compare effective contact search permissions, withdraw cached matches, discard stale responses, and reload the submitted query while preserving the search input. The regression in `crm_workspace_test.dart` reproduced the stale match before the repair and now covers revocation with unchanged name scope, a delayed pre-revocation response, and customer browsing after clearing the query. All 38 CRM widget tests and 375 Flutter regression tests passed. `dart analyze` and `git diff --check` passed.
- Reverification notes: The checked-in regression reached an authorized phone-only match, held a second pre-revocation request open, and revoked phone read while name scope remained unchanged. The match disappeared while the new query was pending, the late response did not restore it, and clearing the search restored Linzhou. The focused suite passed all 38 cases. See `flutter/test/features/crm_workspace_test.dart:391`.

### V-001: Expired customer names remain visible during list revalidation

- Category: implementation
- Severity: high
- Requirement: Independent Flutter customer and business workspace, “Invalidate a mounted workspace on revocation”, and localized background review.
- Repair status: verified-resolved
- Repair notes: Updated `crm_providers.dart` and `crm_workspace_page.dart` to apply current name authority to list rows, discard unauthorized cached rows and refresh the affected list. The CRM widget regression holds the summary refresh open, checks that the expired row and tap target disappear, and confirms a stale list response cannot restore the row. `dart analyze` and all 374 Flutter tests passed.
- Reverification notes: The focused Flutter case holds permission and list requests open past one of two name deadlines. The expired row and its tap target disappear, the other row remains, and completing a stale response leaves the expired name hidden. See `flutter/test/features/crm_workspace_test.dart:338`.

### V-002: Company-wide legacy task links lose customer-specific references

- Category: implementation
- Severity: medium
- Requirement: Founder-managed functional permissions and customer scopes, preservation of legacy ordinary-task customer references and proposal compatibility.
- Repair status: verified-resolved
- Repair notes: Updated `CrmPermissions.java` to preserve the ordinary task link read after the linked customer's name check. Added disposable fixture checks in `check_apply_refine_crm_workspace.py` for both link scopes on task detail and list, hidden references without name authority, and denied CRM task reads. All 92 refinement checks, 96 Chapter 5 checks and 304 Maven tests passed. The backend JAR was rebuilt.
- Reverification notes: The 92-check live suite verifies selected-customer and company-wide legacy link rows in ordinary task detail and list with a selected-customer name grant. The no-name customer stays hidden in both responses and the CRM task endpoint returns 403. See `backend/scripts/check_apply_refine_crm_workspace.py:379`.

### V-003: The order of immediately effective items changes batch grant acceptance

- Category: implementation
- Severity: medium
- Requirement: Other grants must be covered by existing or same-batch name authority, with atomic persistence.
- Repair status: verified-resolved
- Repair notes: Updated `CrmPermissions.java` to capture one default effective instant per batch. The disposable fixture in `check_apply_refine_crm_workspace.py` resets its grants between permutations, checks the two entries share one start instant, and verifies that the explicit uncovered batch returns 400 and rolls back. All 92 refinement checks and 304 Maven tests passed.
- Reverification notes: Live requests in both orders, with fixture rows cleared between them, return HTTP 200 with two entries sharing a start instant. The explicit under-covered batch still returns 400 with zero persisted rows. See `backend/scripts/check_apply_refine_crm_workspace.py:399`.

### V-004: Current grants show a dependent grant after name coverage is revoked

- Category: implementation
- Severity: medium
- Requirement: Founder-managed functional permissions and customer scopes, the “当前生效授权” list and immediate loss of dependent permissions.
- Repair status: verified-resolved
- Repair notes: Updated `CrmPermissions.java` to share the current name-coverage predicate across authorization and current-grant reporting. The disposable fixture in `check_apply_refine_crm_workspace.py` verifies that remaining company-wide name authority preserves the active contact grant, then confirms that revoking it removes the grant from the active response and marks the management row inactive. The CRM widget regression exercises revoke and the refreshed list. All 92 refinement checks, 96 Chapter 5 checks, 304 Maven tests and 374 Flutter tests passed.
- Reverification notes: Live current-grant results retain the dependent when another covering name grant remains. After the last covering grant is revoked, the current API excludes the dependent and the management API marks it inactive. The Flutter revoke test confirms the refreshed current view removes the row. See `backend/scripts/check_apply_refine_crm_workspace.py:486` and `flutter/test/features/crm_workspace_test.dart:866`.

### V-005: Personal phone and email require an unrelated type grant to render

- Category: implementation
- Severity: medium
- Requirement: Customer profiles and generic business records, independently readable basic fields and hidden ungranted fields.
- Repair status: verified-resolved
- Repair notes: Updated `crm_customer_page.dart` to render projected and authorized contact fields when type is withheld. The CRM widget regressions cover a populated phone and a permitted empty email, with type and the unrelated contact field absent. `dart analyze` and all 374 Flutter tests passed.
- Reverification notes: The focused Flutter suite shows the phone's value and the empty granted email as 未设置 when each is granted separately with name and with no kind in the response. Both cases keep the ungranted field hidden. See `flutter/test/features/crm_workspace_test.dart:943`.
