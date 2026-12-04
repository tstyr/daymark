create table daymark_private.classroom_browser_grants (
  user_id uuid primary key references auth.users(id) on delete cascade,
  digest text not null unique,
  issued_at timestamptz not null default now(),
  synced_at timestamptz,
  result jsonb
);

create function public.daymark_classroom_browser(p_action text,p_owner uuid,p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  owner_id uuid := p_owner;
  grant_row daymark_private.classroom_browser_grants%rowtype;
  existing public.workspace_records%rowtype;
  item jsonb;
  task_id uuid;
  payload_fields jsonb;
  assignment_url text;
  added int := 0;
  updated int := 0;
  report jsonb;
begin
  if p_action='ingest' then
    select user_id into owner_id from daymark_private.classroom_browser_grants
      where digest=p_data->>'digest';
    if owner_id is null then return '{"status":"unauthorized"}'::jsonb; end if;
  elsif owner_id is null then
    raise exception 'missing user' using errcode='22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(owner_id::text,4187));
  select * into grant_row from daymark_private.classroom_browser_grants where user_id=owner_id;

  case p_action
    when 'issue' then
      insert into daymark_private.classroom_browser_grants(user_id,digest)
      values(owner_id,p_data->>'digest')
      on conflict (user_id) do update set digest=excluded.digest,issued_at=now(),synced_at=null,result=null;
      return '{"linked":true}'::jsonb;
    when 'revoke' then
      delete from daymark_private.classroom_browser_grants where user_id=owner_id;
      return '{"linked":false}'::jsonb;
    when 'status' then
      return jsonb_build_object('linked',grant_row.user_id is not null,
        'syncedAt',grant_row.synced_at,'result',grant_row.result);
    when 'ingest' then
      if grant_row.digest is distinct from p_data->>'digest' then
        return '{"status":"unauthorized"}'::jsonb;
      end if;
      if grant_row.synced_at > now()-interval '45 seconds' then return '{"status":"rate"}'::jsonb; end if;
    else
      raise exception 'invalid action' using errcode='22023';
  end case;

  for item in select value from jsonb_array_elements(p_data->'items') loop
    assignment_url := item->>'url';
    task_id := (item->>'id')::uuid;
    if exists (select from public.workspace_records where user_id=owner_id and kind='task'
      and deleted_at is null and
      regexp_replace(split_part(payload->>'classroomUrl','?',1),
        '^https://classroom[.]google[.]com/u/[0-9]+/','https://classroom.google.com/')=assignment_url)
    then continue; end if;
    select * into existing from public.workspace_records where user_id=owner_id and id=task_id;
    if existing.id is null then
      insert into public.workspace_records(user_id,id,kind,payload)
      values(owner_id,task_id,'task',jsonb_build_object(
        'title',item->>'title','date',item->>'day','due',item->>'due',
        'classroomImportUrl',assignment_url,'classroomBrowserDueDay',item->>'day',
        'showClassroomDeadline',true));
      added := added+1;
    elsif existing.kind='task' and existing.deleted_at is null
      and existing.payload->>'showClassroomDeadline'='true'
      and existing.payload->>'classroomImportUrl'=assignment_url then
      payload_fields := jsonb_build_object('due',item->>'due','classroomBrowserDueDay',item->>'day');
      if item->>'due' is null or existing.payload->>'date'=coalesce(
        existing.payload->>'classroomBrowserDueDay',existing.payload->>'date') then
        payload_fields := payload_fields || jsonb_build_object('date',item->>'day');
      end if;
      if (existing.payload->>'due' is distinct from item->>'due') or
        (item->>'due' is null and existing.payload->>'date' is distinct from item->>'day') then
        update public.workspace_records set payload=payload||payload_fields,version=version+1,updated_at=now()
          where user_id=owner_id and id=task_id;
        updated := updated+1;
      end if;
    end if;
  end loop;
  report := jsonb_build_object('status','ok','added',added,'updated',updated,'received',jsonb_array_length(p_data->'items'));
  update daymark_private.classroom_browser_grants set synced_at=now(),result=report where user_id=owner_id;
  return report;
end;
$$;
revoke all on function public.daymark_classroom_browser(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.daymark_classroom_browser(text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
