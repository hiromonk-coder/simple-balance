# Family administrator controls — released implementation

## Approved behavior
- Each ordinary family member sees only their own ledger and transaction history.
- The designated administrator can inspect the four enrolled family members and correct transactions.
- Corrections cover date, amount, and transaction type. The cycle is recalculated using the target member's own payday setting.
- Deletion is a separate administrator-only action. A confirmation preview identifies the target member, currency, date, transaction type, and amount; the operation is recorded in the audit log.
- Supported transaction types are salary, extra income, expense, loan, and loan repayment.
- Administrator changes use revision checks to reject stale data rather than overwrite a newer update.

## Released application
- The live GitHub Pages application is served from the `security/harden-family-app-2026-12-05` branch's `test-site/index.html`.
- The Pages artifact and `simple-balance-family-test.html` are kept byte-for-byte identical by CI.
- The administrator screen is gated by the authenticated user's active administrator membership.
- The administrator overview shows the four enrolled accounts, each account's own cloud data and transaction history, and recent audit entries.
- Legacy salary amounts stored in cycle totals are displayed as read-only `給与（周期登録）` entries. They are not fabricated into editable events and the original payload is not rewritten.
- Correction and deletion previews use the same five-type transaction label mapping, so loan and repayment entries are not mislabeled as income.
- The live UI was checked by the owner: all four accounts can sign in; the administrator sees the family overview; member histories and balances are isolated correctly; legacy salary values appear; members without cloud data remain empty.
- A real-world administrator correction or deletion has deliberately not been performed. The first such operation should be made only for a specifically identified real transaction after the administrator verifies its preview.

## Production database and data safety
- The family administrator schema, policies, guarded RPC, and audit table migrations have been applied to the existing Supabase project, and the four intended family memberships have been enrolled.
- Existing family transaction payloads were preserved during rollout; no transaction was edited or deleted as part of implementation.
- Ordinary members cannot read another member's row, the membership list, or the audit log, and cannot invoke the administrator write RPC.
- The administrator write path is database-guarded, revision-checked, restricted to one identified event, and validates date/cycle/type/amount. It does not allow unrelated payload changes.
- Deletion is separate from correction and creates an audit record. The audit includes actor, target, action, event ID, revisions, and before/after payloads.
- The frontend does not have a direct cross-member update path; changes go through the guarded RPC.
- The emergency rollback script disables administrator access and restores own-row-only visibility while preserving membership, audit, and user-data rows.

## Free verification
- No paid Supabase development branch is used. CI starts a disposable PostgreSQL 16 service and uses synthetic test identities only.
- The SQL workflow verifies member isolation, administrator visibility, one-event correction and deletion, all five transaction types, audit records, revision increments, stale-revision rejection, invalid cycle/type rejection, protection against forged audit settings, and non-destructive rollback.
- The UI workflow extracts and syntax-checks the inline JavaScript, checks administrator UI hooks and unique HTML IDs, confirms the Pages artifact matches the tested source, tests payday boundary calculations, and verifies the administrator edit/delete confirmation contract.
- These workflows do not connect to Supabase and do not read or write family data. GitHub Actions usage is subject to included account quota; do not enable paid usage if quota is exhausted.

## Operational safeguards
- Never use real family transactions as test fixtures.
- Do not click a production delete action merely to test the confirmation dialog.
- For a real correction, identify the exact member and transaction first, review the date/type/amount preview, then authorize that specific change.
- For a real deletion, identify the exact member and transaction first and separately confirm deletion after reviewing its preview.
- Keep each member's separate cloud row and backup. Never merge family members' payloads into one shared row.
- The historical `hinabon11@gmail.com` test account is not part of the current four-member family.


## Self-service family invitations
- Each family member creates their own account with their own email address and password. The administrator does not manually create member accounts.
- An active administrator can issue a one-use invitation. The same high-entropy token is available as a shareable URL, a manual invitation code, and a QR code encoding the URL.
- The application UI sets a seven-day expiry. The database RPC enforces an expiry between one hour and 30 days, one redemption, and administrator-only issuance/revocation.
- The raw token is generated with the browser Web Crypto API. Only its SHA-256 hash is stored in the database. Redemption requires an authenticated account with a verified email address. The token is temporarily retained in that browser until email confirmation completes, so the confirmation redirect can remain the existing exact application URL. If the confirmation link is opened on a different device/browser, the user can paste the invitation code from the original invitation message before logging in.
- A redeemed invitation creates an ordinary active family membership. The joining user cannot assign themselves administrator privileges. Existing active memberships continue to sign in without a new invitation.
- The administrator can review issued invitations and revoke unused invitations. Used, expired, and revoked invitations are shown as such.
- The administrator copies the generated URL or code and sends it through their preferred email or messaging app. This release does not automatically send email. The QR code is displayed for scanning.
- The application does not impose a fixed family-member count. Practical capacity depends on the Supabase project plan quotas and resources; this is not a guarantee of unlimited service.
- Existing family memberships and all existing family ledger payloads remain untouched by this feature.
