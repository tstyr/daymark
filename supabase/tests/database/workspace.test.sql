begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(1);

insert into auth.users(id) values
  ('10000000-0000-4000-8000-000000000001'), ('20000000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
do $$
declare
  project constant uuid := '11000000-0000-4000-8000-000000000001';
  note constant uuid := '12000000-0000-4000-8000-000000000002';
  first_result jsonb;
  result jsonb;
  operation constant uuid := 'a0000000-0000-4000-8000-000000000001';
begin
  first_result := public.apply_workspace_record(project,'project','{"title":"Synthetic project"}',0,false,operation);
  result := public.apply_workspace_record(project,'project','{"title":"Synthetic project"}',0,false,operation);
  if result <> first_result or result->>'status' <> 'applied' then raise exception 'mutation replay changed result'; end if;
  result := public.apply_workspace_record(project,'project','{"title":"Stale edit"}',0,false,gen_random_uuid());
  if result->>'status' <> 'conflict' then raise exception 'stale mutation was applied'; end if;
  perform public.apply_workspace_record(note,'note','{"title":"Synthetic note","body":"A"}',0,false,gen_random_uuid());
  perform public.apply_workspace_record(note,'note','{"title":"Synthetic note","body":"B"}',1,false,gen_random_uuid());
  if (select count(*) from public.note_revisions) <> 1 then raise exception 'note revision missing'; end if;
  result := public.command_focus_timer('start',0,gen_random_uuid(),'{"mode":"stopwatch","projectId":"11000000-0000-4000-8000-000000000001"}');
  if result->>'status' <> 'applied' then raise exception 'timer was not started'; end if;
  result := public.command_focus_timer('start',0,gen_random_uuid(),'{"mode":"stopwatch"}');
  if result->>'status' <> 'conflict' then raise exception 'multiple active timers allowed'; end if;
  perform pg_sleep(1.05);
  result := public.command_focus_timer('end',1,operation);
  if result->'timer'->>'state' <> 'ended' then raise exception 'timer did not end'; end if;
  perform public.command_focus_timer('end',1,operation);
  if (select count(*) from public.focus_sessions) <> 1 then raise exception 'timer history duplicates'; end if;
end $$;

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
do $$
declare
  project constant uuid := '11000000-0000-4000-8000-000000000001';
  result jsonb;
begin
  if (select count(*) from public.workspace_records) <> 0 or (select count(*) from public.note_revisions) <> 0 or
      (select count(*) from public.active_timers) <> 0 or (select count(*) from public.focus_sessions) <> 0 then
    raise exception 'cross-owner read exposed data';
  end if;
  begin
    perform public.apply_workspace_record(gen_random_uuid(),'task',jsonb_build_object('title','Synthetic task','projectId',project),0,false,gen_random_uuid());
    raise exception 'cross-owner relation accepted';
  exception when foreign_key_violation then null;
  end;
  begin
    update public.workspace_records set payload='{}' where id=project;
    raise exception 'direct write permitted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.daymark_google_edge('credential', auth.uid(), 'calendar', '{}');
    raise exception 'private edge storage exposed';
  exception when insufficient_privilege then null;
  end;
  result := public.apply_workspace_record(project,'project','{"title":"Different owner"}',1,true,gen_random_uuid());
  if result->>'status' <> 'conflict' or result->'record' <> 'null'::jsonb then
    raise exception 'cross-owner deletion or disclosure allowed';
  end if;
end $$;
reset role;

set local role anon;
do $$ begin
  begin
    perform public.read_focus_timer();
    raise exception 'anonymous timer access allowed';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

create temporary table synthetic_callback_result(value jsonb);
grant select, insert on synthetic_callback_result to service_role;
set local role service_role;
do $$
declare
  owner_id uuid := '10000000-0000-4000-8000-000000000001';
  first_result jsonb;
  second_result jsonb;
begin
  perform public.daymark_google_edge('issue',owner_id,'calendar','{"digest":"synthetic-state","verifier":"mock-only"}');
  first_result := public.daymark_google_edge('consume',null,null,'{"digest":"synthetic-state"}');
  second_result := public.daymark_google_edge('consume',null,null,'{"digest":"synthetic-state"}');
  if first_result->>'user_id' is distinct from owner_id::text or second_result is not null then
    raise exception 'Google state not bound to the actor or not single use';
  end if;
  perform public.daymark_google_edge('store',owner_id,'calendar','{"sealed":"synthetic-ciphertext"}');
  first_result := public.daymark_google_edge('acquire',owner_id,'calendar','{}');
  second_result := public.daymark_google_edge('acquire',owner_id,'calendar','{}');
  if first_result->>'status' <> 'ok' or second_result->>'status' <> 'rate' then
    raise exception 'Google synchronization did not serialize requests';
  end if;
  insert into synthetic_callback_result values(first_result);
  perform public.daymark_google_edge('incoming',owner_id,'calendar',jsonb_build_object(
    'lease',first_result->>'lease','collection','test-calendar','externalId','test-event','etag','initial',
    'payload','{"title":"Synthetic event","start":"2026-12-02","end":"2026-12-03","allDay":true,"externalId":"test-event","readOnly":true}'::jsonb));
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
do $$
declare row_id uuid;
begin
  select id into row_id from public.workspace_records where kind='event';
  if row_id is null then raise exception 'Google event was not imported'; end if;
  begin
    perform public.apply_workspace_record(row_id,'event','{"title":"Modified","start":"2026-12-02","end":"2026-12-03","allDay":true,"externalId":"test-event","readOnly":true}',1,false,gen_random_uuid());
    raise exception 'read-only Google event was writable';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

delete from auth.users where id='10000000-0000-4000-8000-000000000001';
do $$ begin
  if exists (select from public.workspace_records where user_id='10000000-0000-4000-8000-000000000001') or
     exists (select from public.focus_sessions where user_id='10000000-0000-4000-8000-000000000001') then
    raise exception 'owner deletion did not remove app records';
  end if;
end $$;

select pass('Workspace ownership, private storage, revisions, mutation replay and timer locking');
select * from finish();
rollback;
