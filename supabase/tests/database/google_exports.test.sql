begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(1);

insert into auth.users(id) values
  ('e0000000-0000-4000-8000-000000000001'), ('e0000000-0000-4000-8000-000000000002');
insert into public.workspace_records(user_id,id,kind,payload) values
  ('e0000000-0000-4000-8000-000000000001','e1000000-0000-4000-8000-000000000001','task','{"title":"Synthetic","estimate":30}'),
  ('e0000000-0000-4000-8000-000000000002','e1000000-0000-4000-8000-000000000002','task','{"title":"Different owner"}');
set local role service_role;
do $$
declare
  actor constant uuid := 'e0000000-0000-4000-8000-000000000001';
  mine constant uuid := 'e1000000-0000-4000-8000-000000000001';
  other constant uuid := 'e1000000-0000-4000-8000-000000000002';
  destination constant text := 'synthetic-list';
  lease text;
  request jsonb;
  result jsonb;
begin
  perform public.daymark_google_edge('store',actor,'tasks','{"sealed":"synthetic-ciphertext"}');
  lease := public.daymark_google_edge('acquire',actor,'tasks','{}')->>'lease';
  perform public.daymark_google_edge('checkpoint',actor,'tasks',jsonb_build_object(
    'lease',lease,'collection',destination,'label','Example','writable',true,'cursor','synthetic'));
  request := jsonb_build_object('localId',mine,'collection',destination,'lease',lease);
  result := public.daymark_google_exports('queue',actor,'tasks',request || jsonb_build_object('localId',other));
  if result->>'status' <> 'missing' then raise exception 'other owner record was queued'; end if;
  if public.daymark_google_exports('queue',actor,'tasks',request || '{"collection":"unknown"}')->>'status' <> 'invalid_destination'
    then raise exception 'invalid destination was accepted'; end if;
  if public.daymark_google_exports('queue',actor,'tasks',request)->>'status' <> 'queued'
    then raise exception 'record not queued'; end if;
  if public.daymark_google_exports('claim',actor,'tasks',request)->>'state' <> 'send' or
    public.daymark_google_exports('claim',actor,'tasks',request)->>'state' <> 'awaiting'
    then raise exception 'operation is not replay-safe'; end if;
  perform public.daymark_google_exports('confirm',actor,'tasks',request ||
    '{"externalId":"google-sample","etag":"a","payload":{"externalId":"google-sample","title":"Synthetic","calendarName":"Example","readOnly":false}}');
  if public.daymark_google_exports('targets',actor,'tasks',request)->>'state' <> 'sent' then
    raise exception 'confirmed mapping is absent';
  end if;
end $$;
reset role;

update public.workspace_records set deleted_at=now(),version=version+1
where user_id='e0000000-0000-4000-8000-000000000001' and id='e1000000-0000-4000-8000-000000000001';
set local role service_role;
do $$
declare
  actor constant uuid := 'e0000000-0000-4000-8000-000000000001';
  mine constant uuid := 'e1000000-0000-4000-8000-000000000001';
  lease text := public.daymark_google_edge('credential',actor,'tasks','{}')->>'lease';
  result jsonb;
begin
  perform public.daymark_google_edge('incoming',actor,'tasks',jsonb_build_object(
    'lease',lease,'collection','synthetic-list','externalId','google-sample','etag','b',
    'payload','{"externalId":"google-sample","title":"Edited in Google","calendarName":"Example","readOnly":false}'::jsonb));
  result := public.daymark_google_exports('conflicts',actor,'tasks','{}');
  if not (result @> jsonb_build_array(jsonb_build_object('id',mine,'deleted',true))) then
    raise exception 'locally deleted conflict is inaccessible';
  end if;
  if public.daymark_google_exports('resolve',actor,'tasks',jsonb_build_object('localId',mine,'choice','remote'))->>'status' <> 'resolved'
    then raise exception 'could not adopt Google changes'; end if;
  if public.daymark_google_exports('conflicts',actor,'tasks','{}') <> '[]'::jsonb
    then raise exception 'resolved conflict was retained'; end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','e0000000-0000-4000-8000-000000000001',true);
do $$
begin
  if (select payload->>'estimate' from public.workspace_records where id='e1000000-0000-4000-8000-000000000001') <> '30'
    then raise exception 'export modified app-owned fields'; end if;
  if not exists (select 1 from public.workspace_records where id='e1000000-0000-4000-8000-000000000001'
    and payload->>'title'='Edited in Google' and deleted_at is null)
    then raise exception 'the adopted copy was not restored'; end if;
  begin
    perform public.daymark_google_exports('targets',auth.uid(),'tasks','{}');
    raise exception 'integration administration publicly accessible';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
select pass('Actor ownership, writable destinations, durable claims, mapping and conflict resolution');
select * from finish();
rollback;
