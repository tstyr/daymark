begin;
grant usage on schema daymark_private to supabase_auth_admin;
set local role daymark_owner;
create table if not exists daymark_private.google_test_accounts (email text primary key);
insert into daymark_private.google_test_accounts(email) values ('__DAYMARK_TEST_EMAIL__')
on conflict do nothing;

create or replace function daymark_private.allow_google_tester(event jsonb)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case
    when exists (
      select 1 from daymark_private.google_test_accounts
      where email = lower(event->'user'->>'email')
    ) then '{}'::jsonb
    else jsonb_build_object('error', jsonb_build_object(
      'http_code', 403, 'message', 'This Google account is not registered for the Daymark test.'
    ))
  end
$$;
revoke all on function daymark_private.allow_google_tester(jsonb) from public;
grant execute on function daymark_private.allow_google_tester(jsonb) to supabase_auth_admin;
commit;
