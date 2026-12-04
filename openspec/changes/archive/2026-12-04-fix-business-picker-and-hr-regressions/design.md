## Context

`BusinessRecordFormPage` currently opens a flat employee picker, while `AssigneePicker` already provides the task form's department and team tree, search, and selected-person rows. Statistics already navigate to the normal business detail route. On the personnel page, the target employee ID is set before the asynchronous profile and contract reads complete. The demo seed writes manifest version 4 while `prepare_demo.py` expects version 3.

## Goals / Non-Goals

**Goals**

- Share selection behavior through the existing Flutter widget and leave the candidate policy with each caller.
- Enforce detail visibility in the service so the Flutter route and direct reads return the same projection.
- Keep personnel forms and writes tied to the employee displayed at submission time. Keep repeated demo preparation idempotent.

**Non-Goals**

- Business authorization UI, customer picker, employee directory filters, and expiry notifications are outside this change.
- Existing task assignment semantics, organization permissions, and department structure are outside this change.

## Decisions

1. **Use the task picker inside the existing business selection dialog.** Adapt the business candidate summaries to `PersonSummary` and add optional selection mode and labels to `AssigneePicker` as needed. Task callers keep their defaults, ordered selection, and existing labels. The business dialog holds draft selections until confirmation. It uses replacement semantics for a single owner, disables ordering for participants, and excludes the current owner from the participant candidates. Keep the business candidates API so shared UI does not inherit the task-specific assignment rules. Sharing the widget avoids duplicating organization expansion, search, and selection rendering.
2. **Serve two projections from the existing business detail route.** Resolve the complete customer scope first. If it does not cover the record, allow only a separately constructed, field-limited projection for a currently authorized statistics user and an occurred record with a contribution in the same company. Use an explicit summary discriminator and keep the existing full response compatible. Derive summary text from the type and date. Restore customer detail access to its normal customer or business scope. Keeping the existing route preserves navigation and links. Building the summary separately lets service tests assert the entire set of returned fields without relying on Flutter to hide data.
3. **Publish one current HR detail after both reads complete.** Capture the requested employee, request sequence, and session epoch. Fetch the profile and contracts into local values and publish both only if the request still owns the detail view. Invalidate outstanding loads on navigation or logout. The write handlers capture the ID from the displayed detail and use that captured ID through submission and conditional refresh. The request sequence handles response order, while checking the visible detail prevents writes from following a subsequent navigation.
4. **Align the demo preflight and report the stored version.** Use one supported-version constant in the Python preflight and include it in mismatch feedback. Print the actual version returned by `manifest()`, so the command output and manifest file agree. Keep the seed version, normal startup, and existing target and marker checks. The approved way to demonstrate the new seed on an older fixture remains an explicit new empty demo database or controlled rebuild, which preserves user edits when repeat preparation is requested.

## Risks / Trade-offs

- Shared picker defaults affect both task creation and reopening. Verify task ordering and labels alongside business single and multiple selection, including a narrow-screen dialog.
- A limited statistics account could get private fields if the full payload is reused. Check the complete summary field set, customer detail access, and authorization changes in integration coverage.
- An HR save can finish after switching employees. Use delayed responses in the existing browser coverage to check displayed content, write targets, and refresh behavior.
- The demo regression script has exact assertions for the two original departments. Check those named departments and the new HR department, their expected heads, and existing data preservation on repeat.

## Migration Plan

Deploy the Flutter and backend detail changes together so the app can recognize both response forms. There is no database schema change. Validate demo preparation with an isolated current-version database and use the existing explicit setup path for historical demo versions.
