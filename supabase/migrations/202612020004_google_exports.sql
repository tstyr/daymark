create table daymark_private.google_exports (
  user_id uuid not null,
  service text not null,
  local_id uuid not null,
  collection text not null,
  submitted_version integer,
  primary key (user_id,service,local_id),
  foreign key (user_id,service) references daymark_private.google_grants(user_id,service) on delete cascade,
  foreign key (user_id,local_id) references public.workspace_records(user_id,id) on delete cascade
);

create index google_export_destination on daymark_private.google_exports (user_id,service,collection);

create function public.daymark_google_exports(p_action text,p_owner uuid,p_service text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  grant_row daymark_private.google_grants%rowtype;
  target daymark_private.google_exports%rowtype;
  local_row public.workspace_records%rowtype;
  link_row daymark_private.google_links%rowtype;
  record_id uuid := nullif(p_data->>'localId','')::uuid;
  destination text := p_data->>'collection';
  public_snapshot jsonb := p_data->'payload';
  external_id_value text := p_data->>'externalId';
  record_kind text;
begin
  if p_owner is null or p_service is null or p_service not in ('calendar','tasks') then
    raise exception 'invalid integration' using errcode = '22023';
  end if;
  record_kind := case p_service when 'calendar' then 'event' else 'task' end;
  perform pg_advisory_xact_lock(hashtextextended(p_owner::text, 4187));
  select * into grant_row from daymark_private.google_grants where user_id=p_owner and service=p_service;
  select * into target from daymark_private.google_exports where user_id=p_owner and service=p_service and local_id=record_id;
  select * into local_row from public.workspace_records where user_id=p_owner and id=record_id and kind=record_kind;
  select * into link_row from daymark_private.google_links where user_id=p_owner and service=p_service and local_id=record_id;

  if p_action = 'targets' then
    return jsonb_build_object(
      'linked', grant_row.user_id is not null and not grant_row.reconnect,
      'state', case
        when link_row.conflicted then 'conflict'
        when link_row.local_id is not null then 'sent'
        when target.submitted_version is not null then 'awaiting'
        when target.local_id is not null then 'queued'
        else 'local' end,
      'canKeepLocal',link_row.conflicted and not link_row.remote_deleted and
        not coalesce(link_row.remote_snapshot->>'readOnly' = 'true', false),
      'destinations',coalesce((select jsonb_agg(jsonb_build_object('id',collection,'label',label) order by label,collection)
        from daymark_private.google_cursors where user_id=p_owner and service=p_service and writable
        and not grant_row.reconnect), '[]'::jsonb)
    );
  end if;

  if grant_row.user_id is null or grant_row.reconnect then return jsonb_build_object('status','not_connected'); end if;
  if p_action = 'conflicts' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,'deleted',c.deleted)
      order by c.updated_at,c.id) from (
      select r.id,r.payload->>'title' as title,r.deleted_at is not null as deleted,r.updated_at
      from daymark_private.google_links l
      join public.workspace_records r on r.user_id=l.user_id and r.id=l.local_id
      where l.user_id=p_owner and l.service=p_service and l.conflicted
      order by r.updated_at,r.id limit 100
    ) c), '[]'::jsonb);
  end if;
  if p_action = 'queue' then
    if local_row.id is null or local_row.deleted_at is not null then return jsonb_build_object('status','missing'); end if;
    if link_row.local_id is not null then return jsonb_build_object('status','sent'); end if;
    if target.local_id is not null then
      return jsonb_build_object('status',case when target.submitted_version is null then 'queued' else 'awaiting' end);
    end if;
    if nullif(local_row.payload->>'repeat','') is not null or
      (p_service = 'tasks' and nullif(local_row.payload->>'parentId','') is not null) then
      return jsonb_build_object('status','unsupported');
    end if;
    if not exists(select 1 from daymark_private.google_cursors
      where user_id=p_owner and service=p_service and collection=destination and writable) then
      return jsonb_build_object('status','invalid_destination');
    end if;
    insert into daymark_private.google_exports(user_id,service,local_id,collection)
      values(p_owner,p_service,record_id,destination);
    return jsonb_build_object('status','queued');
  end if;

  if p_action = 'resolve' then
    if not coalesce(link_row.conflicted,false) then return jsonb_build_object('status','unchanged'); end if;
    if p_data->>'choice' = 'remote' then
      update public.workspace_records set version=version+1,updated_at=now(),
        payload=case when link_row.remote_deleted then payload else payload || link_row.remote_snapshot end,
        deleted_at=case when link_row.remote_deleted then now() else null end
        where user_id=p_owner and id=record_id returning * into local_row;
      update daymark_private.google_links set conflicted=false,synchronized_version=local_row.version
        where user_id=p_owner and service=p_service and local_id=record_id;
    elsif p_data->>'choice' = 'local' and not link_row.remote_deleted and
      not coalesce(link_row.remote_snapshot->>'readOnly' = 'true',false) then
      update daymark_private.google_links set conflicted=false,synchronized_version=0
        where user_id=p_owner and service=p_service and local_id=record_id;
    else return jsonb_build_object('status','unsupported');
    end if;
    return jsonb_build_object('status','resolved');
  end if;

  if grant_row.lease is null or grant_row.lease_until < now() or grant_row.lease::text is distinct from p_data->>'lease' then
    raise exception 'expired synchronization lease' using errcode = '42501';
  end if;
  if p_action = 'list' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',local_id,'awaiting',awaiting) order by local_id) from (
      select e.local_id,e.submitted_version is not null as awaiting from daymark_private.google_exports e
      join public.workspace_records r on r.user_id=e.user_id and r.id=e.local_id
      where e.user_id=p_owner and e.service=p_service and e.collection=destination
        and (e.submitted_version is not null or r.deleted_at is null)
      order by e.local_id limit 100
    ) eligible), '[]'::jsonb);
  end if;
  if p_action = 'prune' then
    update daymark_private.google_cursors set writable=false
      where user_id=p_owner and service=p_service and not (p_data->'seen' ? collection);
    return '{}'::jsonb;
  end if;

  if target.local_id is null or target.collection is distinct from destination or local_row.id is null then
    return null;
  end if;
  case p_action
    when 'claim' then
      if target.submitted_version is not null then
        return jsonb_build_object('state','awaiting','payload',local_row.payload,'deleted',local_row.deleted_at is not null);
      end if;
      if local_row.deleted_at is not null or nullif(local_row.payload->>'repeat','') is not null or
        (p_service='tasks' and nullif(local_row.payload->>'parentId','') is not null) then return null; end if;
      update daymark_private.google_exports set submitted_version=local_row.version
        where user_id=p_owner and service=p_service and local_id=record_id;
      return jsonb_build_object('state','send','payload',local_row.payload);
    when 'release' then
      update daymark_private.google_exports set submitted_version=null
        where user_id=p_owner and service=p_service and local_id=record_id;
      return '{}'::jsonb;
    when 'confirm' then
      if target.submitted_version is null then return null; end if;
      if jsonb_typeof(public_snapshot) is distinct from 'object' or nullif(external_id_value,'') is null or
        public_snapshot->>'externalId' is distinct from external_id_value then
        raise exception 'invalid confirmed record' using errcode = '22023';
      end if;
      if exists(select 1 from daymark_private.google_links where user_id=p_owner and service=p_service
        and collection=destination and external_id=external_id_value) then return null; end if;
      -- Preserve edits and deletes made while the remote request was running.
      insert into daymark_private.google_links(user_id, service, collection, external_id, local_id, etag, synchronized_version, remote_snapshot)
        values(p_owner,p_service,destination,external_id_value,record_id,coalesce(p_data->>'etag',''),
          case when local_row.version=target.submitted_version then local_row.version+1 else target.submitted_version end,public_snapshot);
      update public.workspace_records set payload=payload || jsonb_build_object(
          'externalId',external_id_value,'calendarName',public_snapshot->>'calendarName','readOnly',public_snapshot->'readOnly'),
        version=version+1,updated_at=now() where user_id=p_owner and id=record_id;
      delete from daymark_private.google_exports where user_id=p_owner and service=p_service and local_id=record_id;
      return jsonb_build_object('status','sent');
    else return null;
  end case;
end;
$$;

revoke all on function public.daymark_google_exports(text,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.daymark_google_exports(text,uuid,text,jsonb) to service_role;
