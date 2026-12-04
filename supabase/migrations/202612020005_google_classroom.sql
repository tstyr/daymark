alter table daymark_private.google_states drop constraint google_states_service_check,
  add constraint google_states_service_check
    check (service in ('calendar','tasks','classroom','classroom-files'));
alter table daymark_private.google_grants drop constraint google_grants_service_check,
  add constraint google_grants_service_check
    check (service in ('calendar','tasks','classroom','classroom-files'));

create function public.daymark_google_classroom(p_action text,p_owner uuid,p_service text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  grant_row daymark_private.google_grants%rowtype;
  lease_key uuid;
  item jsonb;
  fields jsonb;
  record_id uuid;
  record_version integer;
begin
  if p_owner is null or p_service is null or p_service not in ('classroom','classroom-files') then
    raise exception 'invalid connection' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_owner::text, 4187));
  select * into grant_row from daymark_private.google_grants where user_id=p_owner and service=p_service;
  case p_action
    when 'issue' then
      delete from daymark_private.google_states where expires_at < now() or (user_id=p_owner and service=p_service);
      insert into daymark_private.google_states values(p_data->>'digest',p_owner,p_service,p_data->>'verifier',now()+interval '7 minutes');
      return '{}'::jsonb;
    when 'store' then
      insert into daymark_private.google_grants(user_id,service,sealed) values(p_owner,p_service,p_data->>'sealed')
      on conflict (user_id,service) do update set sealed=excluded.sealed,reconnect=false,lease=null,lease_until=null,attempted_at=null;
      return '{}'::jsonb;
    when 'status' then
      return jsonb_build_object('linked',grant_row.user_id is not null and not grant_row.reconnect,
        'needsConsent',coalesce(grant_row.reconnect,false),'syncedAt',grant_row.synced_at);
    when 'credential' then
      return case when not grant_row.reconnect then to_jsonb(grant_row) end;
    when 'attachment' then
      return to_jsonb(exists (
        select 1 from daymark_private.google_links l
        join public.workspace_records r on (r.user_id,r.id)=(l.user_id,l.local_id)
        where l.user_id=p_owner and l.service='classroom' and l.local_id=(p_data->>'localId')::uuid
          and r.deleted_at is null and r.payload->'classroomMaterials' @> jsonb_build_array(jsonb_build_object('id',p_data->>'file'))
          and coalesce((select not reconnect from daymark_private.google_grants
            where user_id=p_owner and service='classroom'),false)
      ));
    when 'disconnect' then
      if p_service='classroom' then
        update public.workspace_records r set
          payload='{}'::jsonb,deleted_at=now(),updated_at=now(),version=r.version+1
          from daymark_private.google_links l
          where l.user_id=p_owner and l.service=p_service and (r.user_id,r.id)=(l.user_id,l.local_id)
            and r.deleted_at is null;
        delete from daymark_private.mutations m using daymark_private.google_links l
          where l.user_id=p_owner and l.service=p_service and m.user_id=l.user_id and m.request->>0=l.local_id::text;
      end if;
      delete from daymark_private.google_states where user_id=p_owner and service=p_service;
      delete from daymark_private.google_grants where user_id=p_owner and service=p_service;
      return '{}'::jsonb;
    when 'acquire' then
      if grant_row.user_id is null or grant_row.reconnect then return jsonb_build_object('status','authorization'); end if;
      if grant_row.lease_until > now() or grant_row.attempted_at > now() - interval '1 minute' then
        return jsonb_build_object('status','rate');
      end if;
      lease_key := gen_random_uuid();
      update daymark_private.google_grants set lease=lease_key,lease_until=now()+interval '3 minutes',attempted_at=now()
        where user_id=p_owner and service=p_service;
      return jsonb_build_object('status','ok','lease',lease_key,'sealed',grant_row.sealed);
    else null;
  end case;

  if grant_row.lease is null or grant_row.lease_until < now() or grant_row.lease::text is distinct from p_data->>'lease' then
    raise exception 'expired synchronization lease' using errcode = '42501';
  end if;
  if p_action='finish' then
    update daymark_private.google_grants set lease=null,lease_until=null,
      sealed=coalesce(p_data->>'sealed',sealed),
      reconnect=coalesce((p_data->>'reconnect')::boolean,false),
      synced_at=case when (p_data->>'ok')::boolean then now() else synced_at end
      where user_id=p_owner and service=p_service;
    return '{}'::jsonb;
  end if;
  if p_action<>'snapshot' or p_service<>'classroom' or jsonb_typeof(p_data->'assignments') is distinct from 'array' then
    raise exception 'invalid classroom action' using errcode = '22023';
  end if;

  for item in select value from jsonb_array_elements(p_data->'assignments') loop
    select local_id into record_id from daymark_private.google_links
      where user_id=p_owner and service=p_service and collection=item->>'course' and external_id=item->>'work';
    record_id := coalesce(record_id,gen_random_uuid());
    fields := item->'payload';
    insert into public.workspace_records as r(user_id,id,kind,payload,version)
    values(p_owner,record_id,'task',fields,1)
    on conflict (user_id,id) do update set
      payload=(r.payload - array['title','details','classroomCourse','classroomUrl','classroomStatus',
        'classroomLate','classroomMaterials','externalId','readOnly','done','date','due']) || excluded.payload,
      version=r.version+1,updated_at=now(),deleted_at=null
    where r.deleted_at is not null or
      r.payload is distinct from (r.payload - array['title','details','classroomCourse','classroomUrl','classroomStatus',
        'classroomLate','classroomMaterials','externalId','readOnly','done','date','due']) || excluded.payload
    returning version into record_version;
    if record_version is not null then
      insert into daymark_private.google_links(user_id,service,collection,external_id,local_id,etag,synchronized_version)
      values(p_owner,p_service,item->>'course',item->>'work',record_id,'',record_version)
      on conflict (user_id,service,collection,external_id) do update
        set synchronized_version=excluded.synchronized_version;
    end if;
  end loop;
  with incoming as (
    select entry->>'course' as course,entry->>'work' as work
      from jsonb_array_elements(p_data->'assignments') as entry
  ), removed as (
    select local_id from daymark_private.google_links l
    where l.user_id=p_owner and l.service=p_service
      and not exists(select 1 from incoming i where i.course=l.collection and i.work=l.external_id)
  ), cleared as (
    update public.workspace_records r set payload='{}'::jsonb,deleted_at=now(),updated_at=now(),version=r.version+1
      from removed d where r.user_id=p_owner and r.id=d.local_id and r.deleted_at is null
  )
  delete from daymark_private.mutations m using removed d where m.user_id=p_owner and m.request->>0=d.local_id::text;
  return '{}'::jsonb;
end;
$$;
revoke all on function public.daymark_google_classroom(text,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.daymark_google_classroom(text,uuid,text,jsonb) to service_role;
notify pgrst, 'reload schema';
