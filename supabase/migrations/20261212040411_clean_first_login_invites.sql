-- New invitees must start with an empty ledger, even if this auth account
-- has stale device/cloud data from an earlier test. Existing active members
-- keep their data unchanged.
create or replace function private.family_invite_redeem_v2(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_email text;
  v_hash text;
  v_inv public.family_invites%rowtype;
begin
  v_user := (select auth.uid());
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  select lower(u.email)
    into v_email
    from auth.users u
   where u.id = v_user;

  if v_email is null then
    raise exception 'Authenticated email is required';
  end if;

  if not exists (
    select 1 from auth.users u
     where u.id = v_user and u.email_confirmed_at is not null
  ) then
    raise exception 'Email verification is required before joining';
  end if;

  -- Returning members retain their own existing ledger.
  if exists (
    select 1 from public.family_members fm
     where fm.user_id = v_user and fm.is_active
  ) then
    return jsonb_build_object('ok', true, 'new_member', false);
  end if;

  if p_token is null or p_token !~ '^[0-9a-fA-F]{64}$' then
    raise exception 'A valid family invitation code is required';
  end if;

  v_hash := encode(sha256(convert_to(lower(p_token), 'UTF8')), 'hex');

  select * into v_inv
    from public.family_invites fi
   where fi.token_hash = v_hash
   for update;

  if not found
     or v_inv.revoked_at is not null
     or v_inv.expires_at <= now()
     or v_inv.use_count >= v_inv.max_uses then
    raise exception 'Invitation is invalid, expired, revoked, or already used';
  end if;

  insert into public.family_members(user_id, email, display_name, member_role, is_active)
  values (v_user, v_email, split_part(v_email, '@', 1), 'member', true)
  on conflict (user_id) do nothing;

  if not exists (
    select 1 from public.family_members fm
     where fm.user_id = v_user
       and fm.email = v_email
       and fm.is_active
  ) then
    raise exception 'This account is not eligible to join this family';
  end if;

  -- Reset only the account being admitted by this one-time invitation.
  -- This also replaces any stale test ledger for the same auth user.
  insert into public.family_user_data(user_id, payload, revision, updated_at)
  values (
    v_user,
    '{"startDay":null,"cycles":{},"events":[],"size":"medium"}'::jsonb,
    1,
    now()
  )
  on conflict (user_id) do update
    set payload = excluded.payload,
        revision = public.family_user_data.revision + 1,
        updated_at = now();

  update public.family_invites
     set use_count = use_count + 1,
         used_by = v_user,
         used_at = now()
   where id = v_inv.id
     and use_count < max_uses;

  return jsonb_build_object('ok', true, 'new_member', true);
end;
$$;

revoke all on function private.family_invite_redeem_v2(text) from public, anon;
grant execute on function private.family_invite_redeem_v2(text) to authenticated;

create or replace function public.family_invite_redeem_v2(p_token text)
returns jsonb
language sql
security invoker
set search_path = ''
as $$
  select private.family_invite_redeem_v2($1);
$$;

revoke all on function public.family_invite_redeem_v2(text) from public, anon;
grant execute on function public.family_invite_redeem_v2(text) to authenticated;
