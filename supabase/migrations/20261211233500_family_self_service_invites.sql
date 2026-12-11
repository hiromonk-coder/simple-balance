-- Self-service family membership through one-time administrator invitations.
-- No fixed member-count cap is imposed. Resource usage remains subject to the
-- Supabase project plan and quotas. Existing memberships and ledger rows are untouched.

create table if not exists public.family_invites (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  max_uses integer not null default 1 check (max_uses = 1),
  use_count integer not null default 0 check (use_count between 0 and max_uses),
  used_by uuid references auth.users(id) on delete set null,
  used_at timestamptz,
  revoked_at timestamptz,
  constraint family_invites_expiry_valid check (expires_at > created_at)
);
alter table public.family_invites enable row level security;
revoke all on public.family_invites from public, anon, authenticated;

create or replace function private.family_invite_create(p_token_hash text, p_expires_at timestamptz)
returns table(invite_id uuid, expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_exp timestamptz;
begin
  if (select auth.uid()) is null or not (select private.is_family_admin()) then
    raise exception 'Administrator permission required';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid invitation token hash';
  end if;
  if p_expires_at is null or p_expires_at < now() + interval '1 hour'
     or p_expires_at > now() + interval '30 days' then
    raise exception 'Invitation expiry must be between 1 hour and 30 days';
  end if;
  insert into public.family_invites(token_hash, created_by, expires_at)
    values (p_token_hash, (select auth.uid()), p_expires_at)
    returning id, family_invites.expires_at into v_id, v_exp;
  return query select v_id, v_exp;
end;
$$;
revoke all on function private.family_invite_create(text,timestamptz) from public, anon;
grant execute on function private.family_invite_create(text,timestamptz) to authenticated;

create or replace function public.family_invite_create(p_token_hash text, p_expires_at timestamptz)
returns table(invite_id uuid, expires_at timestamptz)
language sql security invoker set search_path = ''
as $$ select * from private.family_invite_create($1,$2); $$;
revoke all on function public.family_invite_create(text,timestamptz) from public, anon;
grant execute on function public.family_invite_create(text,timestamptz) to authenticated;

create or replace function private.family_invite_redeem(p_token text)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_user uuid; v_email text; v_hash text; v_inv public.family_invites%rowtype;
begin
  v_user := (select auth.uid());
  if v_user is null then raise exception 'Authentication required'; end if;
  select lower(u.email), u.email_confirmed_at
    into v_email, v_hash
    from auth.users u where u.id = v_user;
  if v_email is null then raise exception 'Authenticated email is required'; end if;
  if not exists(select 1 from auth.users u where u.id=v_user and u.email_confirmed_at is not null) then
    raise exception 'Email verification is required before joining';
  end if;
  if exists(select 1 from public.family_members fm where fm.user_id=v_user and fm.is_active) then
    return true;
  end if;
  if p_token is null or p_token !~ '^[0-9a-fA-F]{64}$' then
    raise exception 'A valid family invitation code is required';
  end if;
  v_hash := encode(sha256(convert_to(lower(p_token),'UTF8')),'hex');
  select * into v_inv from public.family_invites fi
   where fi.token_hash=v_hash for update;
  if not found or v_inv.revoked_at is not null or v_inv.expires_at <= now()
     or v_inv.use_count >= v_inv.max_uses then
    raise exception 'Invitation is invalid, expired, revoked, or already used';
  end if;
  insert into public.family_members(user_id,email,display_name,member_role,is_active)
    values(v_user,v_email,split_part(v_email,'@',1),'member',true)
    on conflict (user_id) do nothing;
  if not exists(select 1 from public.family_members fm
    where fm.user_id=v_user and fm.email=v_email and fm.is_active) then
    raise exception 'This account is not eligible to join this family';
  end if;
  update public.family_invites
    set use_count=use_count+1, used_by=v_user, used_at=now()
    where id=v_inv.id and use_count < max_uses;
  return true;
end;
$$;
revoke all on function private.family_invite_redeem(text) from public, anon;
grant execute on function private.family_invite_redeem(text) to authenticated;

create or replace function public.family_invite_redeem(p_token text)
returns boolean language sql security invoker set search_path = ''
as $$ select private.family_invite_redeem($1); $$;
revoke all on function public.family_invite_redeem(text) from public, anon;
grant execute on function public.family_invite_redeem(text) to authenticated;

create or replace function private.family_my_membership_active()
returns boolean language sql stable security definer set search_path = ''
as $$
 select exists(select 1 from public.family_members fm
   where fm.user_id=(select auth.uid()) and fm.is_active)
$$;
revoke all on function private.family_my_membership_active() from public, anon;
grant execute on function private.family_my_membership_active() to authenticated;
create or replace function public.family_my_membership_active()
returns boolean language sql stable security invoker set search_path = ''
as $$ select private.family_my_membership_active(); $$;
revoke all on function public.family_my_membership_active() from public, anon;
grant execute on function public.family_my_membership_active() to authenticated;

create or replace function private.family_invites_list()
returns table(id uuid, created_at timestamptz, expires_at timestamptz, use_count integer, revoked_at timestamptz, used_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
 if (select auth.uid()) is null or not (select private.is_family_admin()) then
   raise exception 'Administrator permission required';
 end if;
 return query select fi.id,fi.created_at,fi.expires_at,fi.use_count,fi.revoked_at,fi.used_at
   from public.family_invites fi order by fi.created_at desc limit 100;
end;
$$;
revoke all on function private.family_invites_list() from public, anon;
grant execute on function private.family_invites_list() to authenticated;
create or replace function public.family_invites_list()
returns table(id uuid, created_at timestamptz, expires_at timestamptz, use_count integer, revoked_at timestamptz, used_at timestamptz)
language sql security invoker set search_path = ''
as $$ select * from private.family_invites_list(); $$;
revoke all on function public.family_invites_list() from public, anon;
grant execute on function public.family_invites_list() to authenticated;

create or replace function private.family_invite_revoke(p_invite_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $$
begin
 if (select auth.uid()) is null or not (select private.is_family_admin()) then
   raise exception 'Administrator permission required';
 end if;
 update public.family_invites set revoked_at=now()
  where id=p_invite_id and revoked_at is null and use_count=0;
 return found;
end;
$$;
revoke all on function private.family_invite_revoke(uuid) from public, anon;
grant execute on function private.family_invite_revoke(uuid) to authenticated;
create or replace function public.family_invite_revoke(p_invite_id uuid)
returns boolean language sql security invoker set search_path = ''
as $$ select private.family_invite_revoke($1); $$;
revoke all on function public.family_invite_revoke(uuid) from public, anon;
grant execute on function public.family_invite_revoke(uuid) to authenticated;
