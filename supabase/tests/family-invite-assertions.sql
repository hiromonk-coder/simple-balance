-- Exercise the invitation path using only disposable synthetic identities.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
do $create_invite$
declare v_token text := repeat('a',64);
begin
  perform * from public.family_invite_create(
    encode(sha256(convert_to(v_token,'UTF8')),'hex'),
    now()+interval '7 days'
  );
end
$create_invite$;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',false);
do $unverified$
begin
  begin
    perform public.family_invite_redeem(repeat('a',64));
    raise exception 'FAIL: unverified email redeemed invitation';
  exception when others then
    if sqlerrm = 'FAIL: unverified email redeemed invitation' then raise; end if;
    if sqlerrm not like 'Email verification is required%' then raise; end if;
  end;
end
$unverified$;
reset role;

update auth.users set email_confirmed_at=now()
where id='00000000-0000-0000-0000-000000000005';

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',false);
select public.family_invite_redeem(repeat('a',64));
do $verified$
begin
  if not public.family_my_membership_active() then
    raise exception 'FAIL: new member membership check failed';
  end if;
end
$verified$;
reset role;
do $membership_assert$
begin
  if not exists(select 1 from public.family_members
    where user_id='00000000-0000-0000-0000-000000000005'
      and member_role='member' and is_active) then
    raise exception 'FAIL: invitation did not create an ordinary family membership';
  end if;
  if (select count(*) from public.family_members) <> 5 then
    raise exception 'FAIL: unexpected family membership count';
  end if;
end
$membership_assert$;
select 'PASS: invitation registration and verified-email gate' as result;
