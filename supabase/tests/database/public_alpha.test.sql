begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(1);

insert into auth.users(id) values
  ('81000000-0000-4000-8000-000000000001'), ('82000000-0000-4000-8000-000000000002');
update daymark_private.workspace_limits set max_records = 4, max_payload_bytes = 1024;

set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
do $$
declare
  project constant uuid := '83000000-0000-4000-8000-000000000003';
  item constant uuid := '84000000-0000-4000-8000-000000000004';
begin
  perform public.workspace_sync_time();
  perform public.apply_workspace_record(project,'project','{"title":"A project"}',0,false,gen_random_uuid());
  begin
    perform public.apply_workspace_record(item,'note',
      jsonb_build_object('title','Large note','body',repeat('a',1024)),0,false,gen_random_uuid());
    raise exception 'byte quota accepted oversized workspace';
  exception when check_violation then null;
  end;
  perform public.apply_workspace_record(item,'note','{"title":"A note"}',0,false,gen_random_uuid());
  perform public.apply_workspace_record(gen_random_uuid(),'task','{"title":"A task"}',0,false,gen_random_uuid());
  perform public.apply_workspace_record(gen_random_uuid(),'event',
    '{"title":"A date","allDay":true,"start":"2030-01-01","end":"2030-01-02"}',0,false,gen_random_uuid());
  begin
    perform public.apply_workspace_record(gen_random_uuid(),'task','{"title":"Above quota"}',0,false,gen_random_uuid());
    raise exception 'record quota accepted fifth record';
  exception when check_violation then null;
  end;
  perform public.apply_workspace_record(item,'note','{"title":"Edited note"}',1,false,gen_random_uuid());
end $$;

select set_config('request.jwt.claim.sub','82000000-0000-4000-8000-000000000002',true);
do $$
declare
  owner_a constant uuid := '81000000-0000-4000-8000-000000000001';
  project constant uuid := '83000000-0000-4000-8000-000000000003';
begin
  if exists (select from public.workspace_records where user_id=owner_a) or
     exists (select from public.note_revisions where user_id=owner_a) then
    raise exception 'cross-account data visible';
  end if;
  begin
    perform public.apply_workspace_record(gen_random_uuid(),'task',
      jsonb_build_object('title','Wrong project','projectId',project),0,false,gen_random_uuid());
    raise exception 'cross-account reference accepted';
  exception when foreign_key_violation then null;
  end;
  perform public.apply_workspace_record(gen_random_uuid(),'studyDeck','{"title":"B deck"}',0,false,gen_random_uuid());
end $$;

reset role;
delete from auth.users where id='81000000-0000-4000-8000-000000000001';
do $$
begin
  if has_function_privilege('anon','public.workspace_sync_time()','execute') or
     has_table_privilege('anon','public.workspace_records','select') or
     has_table_privilege('authenticated','daymark_private.workspace_usage','select') then
    raise exception 'private workspace API exposed';
  end if;
  if exists (select from public.workspace_records where user_id='81000000-0000-4000-8000-000000000001') or
     exists (select from public.note_revisions where user_id='81000000-0000-4000-8000-000000000001') or
     exists (select from daymark_private.mutations where user_id='81000000-0000-4000-8000-000000000001') or
     exists (select from daymark_private.workspace_usage where user_id='81000000-0000-4000-8000-000000000001') then
    raise exception 'deleted account left private records';
  end if;
  if not exists (select from daymark_private.workspace_usage
      where user_id='82000000-0000-4000-8000-000000000002' and records=1) then
    raise exception 'unrelated account or its usage was changed';
  end if;
end $$;
select pass('storage quotas, account separation, clock privileges and deletion');
select * from finish();
rollback;
