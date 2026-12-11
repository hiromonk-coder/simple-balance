-- Disposable PostgreSQL fixture for admin-family-controls.sql.
-- Contains synthetic identities and data only. Never connect this test to Supabase.
create role anon nologin;
create role authenticated nologin;

create schema auth;
create table auth.users (id uuid primary key, email text unique not null, email_confirmed_at timestamptz default now());
insert into auth.users(id,email) values
('00000000-0000-0000-0000-000000000001','admin@example.test'),
('00000000-0000-0000-0000-000000000002','member1@example.test'),
('00000000-0000-0000-0000-000000000003','member2@example.test'),
('00000000-0000-0000-0000-000000000004','member3@example.test');
insert into auth.users(id,email,email_confirmed_at) values
('00000000-0000-0000-0000-000000000005','newmember@example.test',null);
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.family_user_data (
  user_id uuid primary key references auth.users(id),
  payload jsonb not null default '{}'::jsonb,
  revision bigint not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.family_user_data enable row level security;
grant select, insert, update on public.family_user_data to authenticated;

create policy family_user_data_select_own on public.family_user_data
for select to authenticated using ((select auth.uid()) = user_id);
create policy family_user_data_insert_own on public.family_user_data
for insert to authenticated with check ((select auth.uid()) = user_id);
create policy family_user_data_update_own on public.family_user_data
for update to authenticated using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
