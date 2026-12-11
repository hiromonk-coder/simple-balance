-- Synthetic test identities: admin + three ordinary members.
insert into public.family_user_data(user_id,payload,revision) values
('00000000-0000-0000-0000-000000000001','{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"a1","date":"2026-12-01","cycle":"2026-12-01","type":"expense","amount":1}]}}}',1),
('00000000-0000-0000-0000-000000000002','{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-02","cycle":"2026-12-01","type":"expense","amount":10},{"id":"e2","date":"2026-12-03","cycle":"2026-12-01","type":"income","amount":20}]}}}',1),
('00000000-0000-0000-0000-000000000003','{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"b1","date":"2026-12-04","cycle":"2026-12-01","type":"expense","amount":3}]}}}',1),
('00000000-0000-0000-0000-000000000004','{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"c1","date":"2026-12-05","cycle":"2026-12-01","type":"expense","amount":4}]}}}',1);

-- Ordinary member sees exactly one row and cannot see the audit log.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $$
begin
  if (select count(*) from public.family_user_data) <> 1 then
    raise exception 'FAIL: ordinary member can see other family rows';
  end if;
  if (select count(*) from public.family_admin_audit) <> 0 then
    raise exception 'FAIL: ordinary member can see administrator audit';
  end if;
  if (select count(*) from public.family_members) <> 0 then
    raise exception 'FAIL: ordinary member can see the family membership list';
  end if;
  begin
    update public.family_members set member_role='admin'
    where user_id='00000000-0000-0000-0000-000000000002';
    if found then raise exception 'FAIL: ordinary member promoted self to admin'; end if;
  exception when insufficient_privilege then
    null;
  end;
  begin
    update public.family_user_data set payload = payload
    where user_id='00000000-0000-0000-0000-000000000003';
    if found then raise exception 'FAIL: ordinary member updated another member row'; end if;
  end;
  begin
    perform * from public.admin_save_family_user_data(
      '00000000-0000-0000-0000-000000000003',
      '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"b1","date":"2026-12-04","cycle":"2026-12-01","type":"expense","amount":3}]}}}',
      1,'edit_transaction','b1'
    );
    raise exception 'FAIL: ordinary member invoked administrator RPC';
  exception when others then
    if sqlerrm = 'FAIL: ordinary member invoked administrator RPC' then raise; end if;
  end;
end $$;
reset role;

-- Administrator sees all four rows, edits one transaction, then deletes another.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
do $$
declare n integer;
begin
  select count(*) into n from public.family_user_data;
  if n <> 4 then raise exception 'FAIL: administrator cannot see all four members'; end if;
  if (select count(*) from public.family_members) <> 4 then
    raise exception 'FAIL: expected exactly four seeded family memberships';
  end if;
  if (select count(*) from public.family_members where member_role='admin') <> 1 then
    raise exception 'FAIL: expected exactly one seeded administrator';
  end if;
  begin
    update public.family_members set member_role='admin'
    where user_id='00000000-0000-0000-0000-000000000002';
    if found then raise exception 'FAIL: member role self-promotion succeeded'; end if;
  exception when insufficient_privilege then
    null;
  end;
end $$;

select * from public.admin_save_family_user_data(
  '00000000-0000-0000-0000-000000000002',
  '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10","cycle":"2026-12-01","type":"repayment","amount":15},{"id":"e2","date":"2026-12-03","cycle":"2026-12-01","type":"income","amount":20}]}}}',
  1,'edit_transaction','e1'
);
select * from public.admin_save_family_user_data(
  '00000000-0000-0000-0000-000000000002',
  '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10","cycle":"2026-12-01","type":"expense","amount":15}]}}}',
  2,'delete_transaction','e2'
);
do $admin_guard$
declare v_ok boolean;
begin
  -- Verify salary and loan are also valid transaction types.
  perform * from public.admin_save_family_user_data(
    '00000000-0000-0000-0000-000000000002',
    '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10","cycle":"2026-12-01","type":"salary","amount":15},{"id":"e2","date":"2026-12-03","cycle":"2026-12-01","type":"income","amount":20}]}}}',
    2,'edit_transaction','e1'
  );
  perform * from public.admin_save_family_user_data(
    '00000000-0000-0000-0000-000000000002',
    '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10","cycle":"2026-12-01","type":"loan","amount":15},{"id":"e2","date":"2026-12-03","cycle":"2026-12-01","type":"income","amount":20}]}}}',
    3,'edit_transaction','e1'
  );
  if (select count(*) from public.family_admin_audit) <> 3 then
    raise exception 'FAIL: expected three edit audit records';
  end if;
  if (select revision from public.family_user_data where user_id='00000000-0000-0000-0000-000000000002') <> 4 then
    raise exception 'FAIL: revision counter did not advance';
  end if;
  begin
    perform * from public.admin_save_family_user_data(
      '00000000-0000-0000-0000-000000000002',
      '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10","cycle":"2026-12-01","type":"bonus","amount":15},{"id":"e2","date":"2026-12-03","cycle":"2026-12-01","type":"income","amount":20}]}}}',
      4,'edit_transaction','e1'
    );
    raise exception 'FAIL: unsupported transaction type was accepted';
  exception when others then
    if sqlerrm <> 'Unsupported transaction type' then raise; end if;
  end;
  select ok into v_ok from public.admin_save_family_user_data(
    '00000000-0000-0000-0000-000000000002',
    '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10","cycle":"2026-12-01","type":"expense","amount":15}]}}}',
    1,'edit_transaction','e1'
  );
  if v_ok is distinct from false then
    raise exception 'FAIL: stale revision was not rejected';
  end if;
  begin
    perform * from public.admin_save_family_user_data(
      '00000000-0000-0000-0000-000000000002',
      '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10T03:00:00.000Z","cycle":"2026-12-02","type":"expense","amount":15}]}}}',
      3,'edit_transaction','e1'
    );
    raise exception 'FAIL: incorrect cycle was accepted';
  exception when others then
    if sqlerrm = 'FAIL: incorrect cycle was accepted' then raise; end if;
  end;
  begin
    perform * from public.admin_save_family_user_data(
      '00000000-0000-0000-0000-000000000002',
      '{"ledgers":{"JPY":{"events":[{"id":"e1","date":"2026-12-10T03:00:00.000Z","cycle":"2026-12-01","type":"expense","amount":15}]}}}',
      3,'edit_transaction','e1'
    );
    raise exception 'FAIL: date edit without start day was accepted';
  exception when others then
    if sqlerrm = 'FAIL: date edit without start day was accepted' then raise; end if;
  end;
  -- Client-forged GUC values cannot create fake audit entries. Even an
  -- administrator's ordinary self-row update is not logged as a transaction edit.
  perform set_config('app.family_admin_action','edit_transaction',true);
  perform set_config('app.family_admin_event_id','b1',true);
  update public.family_user_data set payload = payload
  where user_id='00000000-0000-0000-0000-000000000001';
  if (select count(*) from public.family_admin_audit) <> 4 then
    raise exception 'FAIL: forged custom GUC created a fake audit record';
  end if;
  update public.family_user_data set payload = payload
  where user_id='00000000-0000-0000-0000-000000000003';
  if found then raise exception 'FAIL: direct cross-member update bypassed admin RPC'; end if;
  perform set_config('app.family_admin_action','',true);
  perform set_config('app.family_admin_event_id','',true);
end $admin_guard$;
reset role;

-- A regular self-save / attempted broad rewrite is blocked by admin RPC guard.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
do $$
begin
  begin
    perform * from public.admin_save_family_user_data(
      '00000000-0000-0000-0000-000000000003',
      '{"startDay":1,"ledgers":{"JPY":{"events":[{"id":"b1","date":"2026-12-04","cycle":"2026-12-01","type":"expense","amount":3}]}},"unrelated_settings":{"startDay":99}',
      1,'edit_transaction','b1'
    );
    raise exception 'FAIL: admin RPC allowed unrelated payload edit';
  exception when others then
    if sqlerrm = 'FAIL: admin RPC allowed unrelated payload edit' then raise; end if;
  end;
end $$;
reset role;

select 'PASS: synthetic family-admin SQL checks completed' as result;
