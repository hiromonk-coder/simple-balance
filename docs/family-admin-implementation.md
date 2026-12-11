# Family administrator controls — implementation notes

## Approved behavior
- Each ordinary member sees and manages only their own ledger.
- The designated administrator account can inspect all four family members and correct transactions.
- Corrections cover date, amount, and transaction type.
- Deletion is a separate administrator-only action with a confirmation step.
- Every administrator change is auditable. Ordinary members never see another member's history.

## Existing baseline
- V5 is served from the security branch's test-site/index.html.
- family_user_data remains one row per auth user with a revision counter.
- save_family_user_data writes only auth.uid()'s own row.
- Existing self-only RLS policies are retained; proposed policies add a narrowly scoped administrator path.
- Events are stored in payload.ledgers[currency].events with id, date, cycle, type, and amount.
- The family list is limited to the four current accounts. The historical hinabon11 test account is excluded.

## Database draft
See supabase/admin-family-controls.sql. It is a reviewable SQL draft, not a migration and has not been applied.
- Private, database-checked administrator role lookup.
- Admin-only family member listing and cross-member SELECT/UPDATE policies.
- Revision-checked administrator save RPC.
- Audit trigger records actor, target, action, transaction ID, revisions, and before/after payloads.
- Transaction deletion removes exactly one event from a member payload; it does not delete the member data row.
- RPC validates that the target event exists exactly once before the change, and remains exactly once for edits or is absent after deletion.

## Frontend implementation required
1. Add an administrator-only family overview using the membership list and RLS-filtered family_user_data.
2. Show each member's daily/monthly history and balances.
3. Add a correction dialog for date, amount, and type. Recalculate cycle using that member's payday settings; never adjust cycle totals manually.
4. Add a separate delete action with a full transaction preview and explicit confirmation.
5. Call the admin RPC with the target's current revision. On conflict, reload and require a fresh review instead of overwriting.
6. Show administrator audit history. Ordinary-member UI must never display another member's details.

## Safety and rollout gates
- No live database schema, row, policy, auth, or public deployment has been changed by this draft.
- Test on an isolated Supabase development branch first. Branch creation can incur hourly charges; obtain the organization-specific cost and approval before creating it.
- Seed exactly four membership records through a controlled owner-only operation. Do not place personal emails or auth UUIDs in this public repository.
- Verify ordinary users cannot select/update another member, call the admin RPC, or read audit rows.
- Verify the administrator can read all four members, correct one event, delete one event, and inspect the audit entry.
- Preserve each member's separate cloud row and backup.
