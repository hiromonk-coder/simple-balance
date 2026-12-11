# Family administrator controls — implementation notes

## Approved behavior
- Each ordinary member sees and manages only their own ledger.
- The designated administrator account can inspect all four family members and correct transactions.
- Corrections cover date, amount, and transaction type. The cycle is recalculated using the target member's own payday settings in the UI.
- Deletion is a separate administrator-only action with a confirmation step.
- Every administrator change is auditable. Ordinary members never see another member's history.

## Existing baseline
- V5 is served from the security branch's `test-site/index.html`.
- `family_user_data` remains one row per auth user with a revision counter.
- Existing self-only RLS policies are retained; proposed policies add a narrowly scoped administrator path.
- Events are stored in `payload.ledgers[currency].events` with id, date, cycle, type, and amount.
- The family list is limited to the four current accounts. The historical `hinabon11` test account is excluded.

## Database draft
See `supabase/admin-family-controls.sql`. It is a reviewable SQL draft, not a migration and has not been applied.
- Private, database-checked administrator role lookup.
- Admin-only family member listing and cross-member SELECT/UPDATE policies.
- Revision-checked administrator save RPC.
- Audit trigger records actor, target, action, transaction ID, revisions, and before/after payloads.
- The RPC requires exactly one target event before an edit/delete and validates the post-action count.
- Additional guard compares the payload with the target event removed, preventing an admin correction from silently changing other transactions, balances, or settings.
- For edits, only date, cycle, type, and amount can change; the event ID and other metadata remain unchanged.

## Free verification path
- No Supabase paid development branch is required or requested.
- A GitHub Actions workflow starts a disposable PostgreSQL 16 service and applies only synthetic test fixtures plus the SQL draft.
- The tests cover ordinary-member isolation (including membership-list and audit visibility), rejection of cross-member updates and non-admin RPC calls, exactly four synthetic memberships with one admin, blocked administrator-side and member-side role changes, one edit, one deletion, audit records, revision increments, stale-revision rejection, forged-audit-setting rejection, invalid cycle rejection, missing start-day rejection, and rejection of unrelated payload changes.
- CI also verifies that the seed template refuses a second run rather than overwriting existing memberships.
- Latest disposable PostgreSQL 16 run passed after the SECURITY DEFINER-only write-path hardening; the final assertion output was `PASS: synthetic family-admin SQL checks completed`.
- The UI syntax/guardrail workflow also runs dedicated tests for payday boundaries, month-end handling, leap years, invalid dates, and missing start-day settings.
- Added a standard timestamped migration file, and CI applies that exact migration to disposable PostgreSQL.
- Added an emergency rollback script that disables admin visibility and RPC execution while preserving membership, audit, and all user-data rows; CI verifies the rollback.
- Added a read-only production preflight SQL script to check the four account matches, cloud-row presence, existing tables, and current RLS policies before rollout.
- Added a follow-up policy migration that consolidates own-row and administrator SELECT access into one policy and applies Supabase's `(select auth.uid())` RLS optimization. The rollback script restores own-row-only SELECT access.
- Added a third migration to permit all five existing app transaction types in administrator corrections; unknown types remain rejected.
- Added a separate owner-only four-account seed template with placeholder identities. It refuses to run if the membership table is non-empty or all four accounts are not matched.
- This workflow does not connect to Supabase, does not use production credentials, and does not read or write any family data.
- GitHub Actions usage is subject to the repository/account's included quota; this workflow is short and uses no paid Supabase resources. If GitHub reports a quota restriction, do not enable paid usage—use a local PostgreSQL/Supabase CLI environment instead.

## Frontend implementation status
- Implemented an administrator-only family overview, gated by the authenticated user's active admin membership.
- Reads the active family list, RLS-filtered family_user_data rows, and recent audit records.
- Renders other members in an isolated display model; it does not replace the administrator's own state, storage key, or local data.
- Added transaction correction for date, amount, and type, with cycle recalculation based on the target member's own startDay setting.
- Added a separate deletion action with a confirmation preview.
- Shows each member's latest recorded cycle balance and the full event history for each currency ledger.
- Date corrections are refused when the target member has no saved start-day setting; unchanged dates retain the existing cycle.
- Both actions call the revision-checked admin RPC; stale revisions are rejected and the view is refreshed rather than overwritten.
- Shows recent administrator audit entries.
- The browser UI has passed the GitHub Actions inline-JavaScript syntax check. Real Supabase/browser integration remains outstanding.

## Safety and rollout gates
- No live database schema, row, policy, auth, or public deployment has been changed by this draft.
- The GitHub feature branch and draft PR are not a public deployment.
- Seed exactly four membership records through a controlled owner-only operation. Do not place personal emails or auth UUIDs in this public repository.
- Before any production rollout, verify ordinary users cannot select/update another member, call the admin RPC, or read audit rows; verify the administrator can read all four members, correct one event, delete one event, and inspect the audit entry.
- Preserve each member's separate cloud row and backup. Never merge member data into a shared row.
