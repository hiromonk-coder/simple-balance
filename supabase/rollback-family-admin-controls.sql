-- Emergency feature rollback for family administrator controls.
-- This disables cross-member visibility and writes while preserving the
-- family membership and audit tables for later review.
-- It does NOT touch public.family_user_data rows or existing own-user policies.
begin;

drop policy if exists family_members_admin_read on public.family_members;
drop policy if exists family_user_data_admin_read on public.family_user_data;
drop policy if exists family_user_data_select_scoped on public.family_user_data;
create policy family_user_data_select_own
on public.family_user_data for select to authenticated
using ((select auth.uid()) = user_id);
drop policy if exists family_admin_audit_admin_read on public.family_admin_audit;

revoke execute on function public.admin_save_family_user_data(uuid, jsonb, bigint, text, text)
  from authenticated, anon, public;
revoke execute on function private.admin_save_family_user_data_internal(uuid, jsonb, bigint, text, text)
  from authenticated, anon, public;

commit;

-- Deliberately retained:
-- - public.family_members (role assignments)
-- - public.family_admin_audit (audit evidence)
-- - private helper functions/schema
-- - all existing family_user_data rows and own-user RLS policies
--
-- To restore the feature, review and re-apply the matching migration and
-- verify the four membership rows before re-enabling the application UI.
