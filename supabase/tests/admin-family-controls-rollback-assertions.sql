-- Verify rollback disables only the administrator feature and preserves data.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
do $$
begin
  if (select count(*) from public.family_user_data) <> 1 then
    raise exception 'FAIL: rollback did not restore admin to own-row visibility';
  end if;
  if (select count(*) from public.family_admin_audit) <> 0 then
    raise exception 'FAIL: rollback left audit rows visible through API';
  end if;
  if has_function_privilege('authenticated',
      'public.admin_save_family_user_data(uuid,jsonb,bigint,text,text)','EXECUTE') then
    raise exception 'FAIL: rollback left admin RPC executable';
  end if;
  if has_function_privilege('authenticated',
      'private.admin_save_family_user_data_internal(uuid,jsonb,bigint,text,text)','EXECUTE') then
    raise exception 'FAIL: rollback left private admin function executable';
  end if;
end $$;
reset role;

do $$
begin
  if (select count(*) from public.family_user_data) <> 4 then
    raise exception 'FAIL: rollback changed member data rows';
  end if;
  if (select count(*) from public.family_members) <> 5 then
    raise exception 'FAIL: rollback removed membership assignments';
  end if;
  if (select count(*) from public.family_admin_audit) <> 4 then
    raise exception 'FAIL: rollback removed audit evidence';
  end if;
  if (select count(*) from public.family_invites) <> 1 then
    raise exception 'FAIL: rollback removed invitation evidence';
  end if;
end $$;

select 'PASS: administrator rollback disabled access and preserved all data' as result;
