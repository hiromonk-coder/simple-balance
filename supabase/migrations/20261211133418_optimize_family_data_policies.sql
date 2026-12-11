-- Consolidate family_user_data SELECT rules and apply auth.uid() initplan optimization.
-- Preserves member self-access and administrator read-only family access.
-- Does not grant cross-member INSERT, UPDATE, or DELETE.

drop policy if exists family_user_data_admin_read on public.family_user_data;
drop policy if exists family_user_data_select_own on public.family_user_data;

create policy family_user_data_select_scoped
on public.family_user_data
for select
to authenticated
using (
  (select auth.uid()) = user_id
  or (
    (select private.is_family_admin())
    and exists (
      select 1
      from public.family_members fm
      where fm.user_id = family_user_data.user_id
        and fm.is_active
    )
  )
);

drop policy if exists family_user_data_insert_own on public.family_user_data;
create policy family_user_data_insert_own
on public.family_user_data
for insert
to authenticated
with check ((select auth.uid()) = user_id);

drop policy if exists family_user_data_update_own on public.family_user_data;
create policy family_user_data_update_own
on public.family_user_data
for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
