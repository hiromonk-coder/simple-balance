-- Read-only production preflight for the family administrator migration.
-- Replace placeholders before running in the Supabase SQL Editor.
-- This script performs SELECTs only; it does not create or modify anything.

with requested(email, intended_role) as (
  values
    ('<ADMIN_ACCOUNT_EMAIL>', 'admin'),
    ('<MEMBER_1_EMAIL>', 'member'),
    ('<MEMBER_2_EMAIL>', 'member'),
    ('<MEMBER_3_EMAIL>', 'member')
)
select
  r.email,
  r.intended_role,
  (u.id is not null) as auth_account_exists,
  (d.user_id is not null) as has_cloud_data_row,
  coalesce(d.revision, 0) as cloud_revision
from requested r
left join auth.users u on lower(u.email)=lower(r.email)
left join public.family_user_data d on d.user_id=u.id
order by r.intended_role, r.email;

select
  to_regclass('public.family_members') is null as membership_table_not_yet_created,
  to_regclass('public.family_admin_audit') is null as audit_table_not_yet_created,
  to_regclass('public.family_user_data') is not null as existing_user_data_table_present;

select
  policyname,
  cmd,
  roles,
  qual,
  with_check
from pg_policies
where schemaname='public'
  and tablename='family_user_data'
order by policyname;

select
  count(*) as existing_family_user_data_rows,
  max(revision) as highest_revision
from public.family_user_data;

-- Expected before rollout:
-- * Exactly four auth accounts exist.
-- * Each account's has_cloud_data_row is reviewed; missing rows are not created here.
-- * membership_table_not_yet_created and audit_table_not_yet_created are true.
-- * Existing family_user_data policies remain own-user-only.
-- * No row, policy, table, function, or auth setting is modified by this script.
