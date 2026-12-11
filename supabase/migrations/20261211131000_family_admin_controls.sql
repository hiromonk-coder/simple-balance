-- Migration: family administrator controls.
-- Apply only after explicit production rollout approval and a fresh backup.
-- This migration creates no membership rows; use the separately reviewed seed template.
-- Keeps each member's payload in public.family_user_data. No shared family ledger.
-- Apply only after staging verification and explicit production rollout approval.

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create table if not exists public.family_members (
  user_id uuid primary key references auth.users(id) on delete restrict,
  email text not null unique,
  display_name text not null,
  member_role text not null check (member_role in ('admin', 'member')),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.family_members enable row level security;
revoke all on public.family_members from public, anon, authenticated;
grant select on public.family_members to authenticated;

create or replace function private.is_family_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.family_members fm
    where fm.user_id = (select auth.uid())
      and fm.member_role = 'admin' and fm.is_active
  );
$$;
revoke all on function private.is_family_admin() from public, anon;
grant execute on function private.is_family_admin() to authenticated;

drop policy if exists family_members_admin_read on public.family_members;
create policy family_members_admin_read
on public.family_members for select to authenticated
using ((select private.is_family_admin()));

drop policy if exists family_user_data_admin_read on public.family_user_data;
create policy family_user_data_admin_read
on public.family_user_data for select to authenticated
using (
  (select private.is_family_admin())
  and exists (select 1 from public.family_members fm
              where fm.user_id = family_user_data.user_id and fm.is_active)
);

-- Deliberately do not add an administrator UPDATE policy. The guarded
-- SECURITY DEFINER RPC below is the only path for cross-member updates.
drop policy if exists family_user_data_admin_update on public.family_user_data;

create table if not exists public.family_admin_audit (
  id bigint generated always as identity primary key,
  actor_user_id uuid not null references auth.users(id),
  target_user_id uuid not null references auth.users(id),
  action text not null check (action in ('edit_transaction', 'delete_transaction', 'admin_update')),
  event_id text,
  old_revision bigint,
  new_revision bigint,
  before_payload jsonb not null,
  after_payload jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.family_admin_audit enable row level security;
revoke all on public.family_admin_audit from public, anon, authenticated;
grant select on public.family_admin_audit to authenticated;

drop policy if exists family_admin_audit_admin_read on public.family_admin_audit;
create policy family_admin_audit_admin_read
on public.family_admin_audit for select to authenticated
using ((select private.is_family_admin()));

-- Audit rows are inserted only inside the guarded SECURITY DEFINER RPC.
-- Client-set custom GUC values are never treated as proof of an admin action.

-- Remove the selected event from a payload so the RPC can prove that no
-- unrelated account data or other transactions were changed.
create or replace function private.family_payload_without_event(p_payload jsonb, p_event_id text)
returns jsonb
language sql
immutable
set search_path = ''
as $family_payload$
  select jsonb_set(
    coalesce(p_payload, '{}'::jsonb),
    '{ledgers}',
    coalesce((
      select jsonb_object_agg(k,
        case when jsonb_typeof(v->'events') = 'array' then
          jsonb_set(v, '{events}', coalesce((
            select jsonb_agg(e order by ord)
            from jsonb_array_elements(v->'events') with ordinality as x(e, ord)
            where e->>'id' is distinct from p_event_id
          ), '[]'::jsonb), true)
        else v end
      )
      from jsonb_each(coalesce(p_payload->'ledgers', '{}'::jsonb)) as t(k, v)
    ), '{}'::jsonb),
    true
  );
$family_payload$;
revoke all on function private.family_payload_without_event(jsonb, text) from public, anon, authenticated;

create or replace function private.admin_save_family_user_data_internal(
  p_target_user_id uuid, p_payload jsonb, p_expected_revision bigint,
  p_action text, p_event_id text
)
returns table(ok boolean, revision bigint, updated_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_payload jsonb;
  v_revision bigint;
  v_updated_at timestamptz;
  v_old_count integer := 0;
  v_new_count integer := 0;
  v_count integer;
  v_ledger jsonb;
  v_old_event jsonb;
  v_new_event jsonb;
  v_old_ledger_key text;
  v_new_ledger_key text;
  v_old_revision bigint;
  v_tx_date date;
  v_cycle_date date;
  v_start_day integer;
  v_cycle_month date;
  v_cycle_day integer;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required'; end if;
  if not (select private.is_family_admin()) then raise exception 'Administrator permission required'; end if;
  if p_action is null or p_action not in ('edit_transaction', 'delete_transaction') then raise exception 'Unsupported administrator action'; end if;
  if p_event_id is null or length(trim(p_event_id)) = 0 then raise exception 'Transaction ID is required'; end if;
  if jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Payload must be a JSON object'; end if;
  if not exists (select 1 from public.family_members fm where fm.user_id = p_target_user_id and fm.is_active) then
    raise exception 'Target is not an active family member';
  end if;

  select d.payload, d.revision, d.updated_at
    into v_old_payload, v_revision, v_updated_at
  from public.family_user_data d where d.user_id = p_target_user_id for update;
  if not found then return query select false, null::bigint, null::timestamptz; return; end if;
  v_old_revision := v_revision;
  if p_expected_revision is null or p_expected_revision <> v_revision then
    return query select false, v_revision, v_updated_at; return;
  end if;

  for v_ledger in select value from jsonb_each(coalesce(v_old_payload->'ledgers', '{}'::jsonb)) loop
    if jsonb_typeof(v_ledger->'events') = 'array' then
      select count(*)::integer into v_count
      from jsonb_array_elements(v_ledger->'events') e where e->>'id' = p_event_id;
      v_old_count := v_old_count + coalesce(v_count, 0);
    end if;
  end loop;

  for v_ledger in select value from jsonb_each(coalesce(p_payload->'ledgers', '{}'::jsonb)) loop
    if jsonb_typeof(v_ledger->'events') = 'array' then
      select count(*)::integer into v_count
      from jsonb_array_elements(v_ledger->'events') e where e->>'id' = p_event_id;
      v_new_count := v_new_count + coalesce(v_count, 0);
    end if;
  end loop;

  if p_action = 'edit_transaction' and (v_old_count <> 1 or v_new_count <> 1) then
    raise exception 'Edited transaction must exist exactly once before and after';
  end if;
  if p_action = 'delete_transaction' and (v_old_count <> 1 or v_new_count <> 0) then
    raise exception 'Deleted transaction must exist exactly once before and be absent after';
  end if;

  -- An administrator action must not silently rewrite other transactions,
  -- balances, settings, or unrelated fields in the member's payload.
  if private.family_payload_without_event(v_old_payload, p_event_id)
       is distinct from private.family_payload_without_event(p_payload, p_event_id) then
    raise exception 'Administrator action may change only the selected transaction';
  end if;

  if p_action = 'edit_transaction' then
    for v_ledger in select value from jsonb_each(coalesce(v_old_payload->'ledgers', '{}'::jsonb)) loop
      if jsonb_typeof(v_ledger->'events') = 'array' then
        select x.e, k.key into v_old_event, v_old_ledger_key
        from jsonb_each(coalesce(v_old_payload->'ledgers', '{}'::jsonb)) as k(key,value)
        cross join lateral jsonb_array_elements(k.value->'events') as x(e)
        where x.e->>'id' = p_event_id;
      end if;
    end loop;
    for v_ledger in select value from jsonb_each(coalesce(p_payload->'ledgers', '{}'::jsonb)) loop
      if jsonb_typeof(v_ledger->'events') = 'array' then
        select x.e, k.key into v_new_event, v_new_ledger_key
        from jsonb_each(coalesce(p_payload->'ledgers', '{}'::jsonb)) as k(key,value)
        cross join lateral jsonb_array_elements(k.value->'events') as x(e)
        where x.e->>'id' = p_event_id;
      end if;
    end loop;
    -- ID and any future metadata remain immutable. Only date, cycle, type,
    -- and amount can change during a correction.
    if v_old_ledger_key is distinct from v_new_ledger_key then
      raise exception 'Transaction currency/ledger cannot be changed';
    end if;
    if (v_old_event - 'date' - 'cycle' - 'type' - 'amount')
         is distinct from (v_new_event - 'date' - 'cycle' - 'type' - 'amount') then
      raise exception 'Only transaction date, cycle, type, and amount may be corrected';
    end if;
    if v_new_event->>'type' is distinct from 'income' and v_new_event->>'type' is distinct from 'expense' then
      raise exception 'Unsupported transaction type';
    end if;
    if jsonb_typeof(v_new_event->'amount') is distinct from 'number'
       or (v_new_event->>'amount')::numeric <= 0
       or trunc((v_new_event->>'amount')::numeric) <> (v_new_event->>'amount')::numeric then
      raise exception 'Transaction amount must be a positive integer';
    end if;
    if coalesce(v_new_event->>'date','') = '' or coalesce(v_new_event->>'cycle','') = '' then
      raise exception 'Transaction date and cycle are required';
    end if;
    v_tx_date := ((v_new_event->>'date')::timestamptz at time zone 'Asia/Tokyo')::date;
    v_cycle_date := (v_new_event->>'cycle')::date;
    v_start_day := nullif(p_payload->>'startDay','')::integer;
    if v_start_day is null or not (v_start_day between 1 and 31 or v_start_day = 99) then
      raise exception 'Target member start day must be configured before changing a transaction date';
    end if;
    v_cycle_month := date_trunc('month', v_tx_date)::date;
    v_cycle_day := case when v_start_day = 99
      then extract(day from (v_cycle_month + interval '1 month - 1 day'))::integer
      else least(v_start_day, extract(day from (v_cycle_month + interval '1 month - 1 day'))::integer)
    end;
    v_cycle_date := v_cycle_month + (v_cycle_day - 1);
    if v_tx_date < v_cycle_date then
      v_cycle_month := (v_cycle_month - interval '1 month')::date;
      v_cycle_day := case when v_start_day = 99
        then extract(day from (v_cycle_month + interval '1 month - 1 day'))::integer
        else least(v_start_day, extract(day from (v_cycle_month + interval '1 month - 1 day'))::integer)
      end;
      v_cycle_date := v_cycle_month + (v_cycle_day - 1);
    end if;
    if v_cycle_date <> (v_new_event->>'cycle')::date then
      raise exception 'Transaction cycle does not match the target member start day';
    end if;
  end if;

  update public.family_user_data d
    set payload = p_payload, revision = d.revision + 1, updated_at = now()
  where d.user_id = p_target_user_id and d.revision = p_expected_revision
  returning d.revision, d.updated_at into v_revision, v_updated_at;
  if not found then return query select false, v_revision, v_updated_at; return; end if;
  insert into public.family_admin_audit (
    actor_user_id, target_user_id, action, event_id,
    old_revision, new_revision, before_payload, after_payload
  ) values (
    (select auth.uid()), p_target_user_id, p_action, p_event_id,
    v_old_revision, v_revision, v_old_payload, p_payload
  );
  return query select true, v_revision, v_updated_at;
end;
$$;
revoke all on function private.admin_save_family_user_data_internal(uuid, jsonb, bigint, text, text) from public, anon;
grant execute on function private.admin_save_family_user_data_internal(uuid, jsonb, bigint, text, text) to authenticated;

-- The exposed public RPC is SECURITY INVOKER only. Privileged work remains
-- inside the non-exposed private schema and checks auth.uid() itself.
create or replace function public.admin_save_family_user_data(
  p_target_user_id uuid, p_payload jsonb, p_expected_revision bigint,
  p_action text, p_event_id text
)
returns table(ok boolean, revision bigint, updated_at timestamptz)
language sql
security invoker
set search_path = ''
as $wrapper$
  select * from private.admin_save_family_user_data_internal($1, $2, $3, $4, $5);
$wrapper$;
revoke all on function public.admin_save_family_user_data(uuid, jsonb, bigint, text, text) from public, anon;
grant execute on function public.admin_save_family_user_data(uuid, jsonb, bigint, text, text) to authenticated;

grant execute on function public.admin_save_family_user_data(uuid, jsonb, bigint, text, text) to authenticated;

