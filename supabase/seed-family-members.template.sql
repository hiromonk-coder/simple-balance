-- Owner-only seed template. Do NOT execute until the four placeholders have
-- been replaced with the exact authenticated account emails and reviewed.
-- This file is intentionally not populated with real family emails or UUIDs.
-- Run only after admin-family-controls.sql has been applied in an approved rollout.
-- The historical hinabon11 test account must NOT be added.
--
-- Safety: abort unless exactly four distinct active auth.users are matched and
-- the family membership table is still empty. This avoids changing existing roles.
begin;

do $$
declare
  v_count integer;
begin
  if exists (select 1 from public.family_members) then
    raise exception 'family_members is not empty; review existing memberships instead of reseeding';
  end if;

  with requested(email, display_name, member_role) as (
    values
      ('<ADMIN_ACCOUNT_EMAIL>', '管理者', 'admin'),
      ('<MEMBER_1_EMAIL>', '家族メンバー1', 'member'),
      ('<MEMBER_2_EMAIL>', '家族メンバー2', 'member'),
      ('<MEMBER_3_EMAIL>', '家族メンバー3', 'member')
  )
  select count(distinct u.id) into v_count
  from requested r
  join auth.users u on lower(u.email) = lower(r.email)
  where r.email not like '<%';

  if v_count <> 4 then
    raise exception 'Expected exactly four real auth.users matches; found %', v_count;
  end if;
end;
$$;

with requested(email, display_name, member_role) as (
  values
    ('<ADMIN_ACCOUNT_EMAIL>', '管理者', 'admin'),
    ('<MEMBER_1_EMAIL>', '家族メンバー1', 'member'),
    ('<MEMBER_2_EMAIL>', '家族メンバー2', 'member'),
    ('<MEMBER_3_EMAIL>', '家族メンバー3', 'member')
)
insert into public.family_members(user_id, email, display_name, member_role)
select u.id, u.email, r.display_name, r.member_role
from requested r
join auth.users u on lower(u.email) = lower(r.email)
where r.email not like '<%';

do $$
begin
  if (select count(*) from public.family_members) <> 4
     or (select count(*) from public.family_members where member_role = 'admin') <> 1
     or not exists (
       select 1 from public.family_members
       where member_role='admin' and lower(email)=lower('<ADMIN_ACCOUNT_EMAIL>')
     ) then
    raise exception 'Family membership seed validation failed; transaction rolled back';
  end if;
end;
$$;

commit;
