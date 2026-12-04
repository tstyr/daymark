create table daymark_private.google_states (
  digest text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  service text not null check (service in ('calendar','tasks')),
  verifier text not null,
  expires_at timestamptz not null
);
create table daymark_private.google_grants (
  user_id uuid not null references auth.users(id) on delete cascade,
  service text not null check (service in ('calendar','tasks')),
  sealed text not null,
  lease uuid,
  lease_until timestamptz,
  attempted_at timestamptz,
  synced_at timestamptz,
  reconnect boolean not null default false,
  primary key (user_id,service)
);
create table daymark_private.google_cursors (
  user_id uuid not null,
  service text not null,
  collection text not null,
  cursor text not null,
  label text not null,
  writable boolean not null,
  primary key (user_id,service,collection),
  foreign key (user_id,service) references daymark_private.google_grants(user_id,service) on delete cascade
);
create table daymark_private.google_links (
  user_id uuid not null,
  service text not null,
  collection text not null,
  external_id text not null,
  local_id uuid not null,
  etag text not null,
  synchronized_version integer not null,
  remote_snapshot jsonb,
  remote_deleted boolean not null default false,
  conflicted boolean not null default false,
  primary key (user_id, service, collection, external_id),
  unique (user_id,service,local_id),
  foreign key (user_id,service) references daymark_private.google_grants(user_id,service) on delete cascade,
  foreign key (user_id,local_id) references public.workspace_records(user_id,id) on delete cascade
);

create function public.daymark_google_edge(p_action text,p_owner uuid,p_service text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  lease_key uuid;
  grant_row daymark_private.google_grants%rowtype;
  link_row daymark_private.google_links%rowtype;
  state_row daymark_private.google_states%rowtype;
  local_row public.workspace_records%rowtype;
  id_value uuid;
  collection_id text := p_data->>'collection';
  external_id_value text := p_data->>'externalId';
  remote_etag text := coalesce(p_data->>'etag','');
  remote_payload jsonb := p_data->'payload';
  remote_gone boolean := coalesce((p_data->>'deleted')::boolean,false);
  relation_id uuid;
  new_kind text := case when p_service = 'calendar' then 'event' else 'task' end;
begin
  if p_action = 'consume' then
    delete from daymark_private.google_states where digest = p_data->>'digest' and expires_at > now() returning * into state_row;
    return case when found then to_jsonb(state_row) else null end;
  end if;
  if p_owner is null or p_service is null or p_service not in ('calendar','tasks') then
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
      delete from daymark_private.google_cursors where user_id=p_owner and service=p_service;
      return '{}'::jsonb;
    when 'status' then
      return jsonb_build_object('linked',grant_row.user_id is not null and not grant_row.reconnect,
        'needsConsent',coalesce(grant_row.reconnect,false),'syncedAt',grant_row.synced_at,
        'conflicts',(select count(*) from daymark_private.google_links where user_id=p_owner and service=p_service and conflicted));
    when 'credential' then
      return to_jsonb(grant_row);
    when 'disconnect' then
      -- Retain app-owned attributes in the local record while removing provider identifiers.
      update public.workspace_records r set
        payload=r.payload - array['externalId','calendarName','externalInstance','externalPosition','readOnly'],
        updated_at=now(),version=r.version+1
        from daymark_private.google_links l
        where l.user_id=p_owner and l.service=p_service and r.user_id=l.user_id and r.id=l.local_id;
      delete from daymark_private.google_states where user_id=p_owner and service=p_service;
      delete from daymark_private.google_grants where user_id=p_owner and service=p_service;
      return '{}'::jsonb;
    when 'acquire' then
      if grant_row.user_id is null or grant_row.reconnect then return jsonb_build_object('status','authorization'); end if;
      if grant_row.lease_until > now() or grant_row.attempted_at > now() - interval '1 minute' then return jsonb_build_object('status','rate'); end if;
      lease_key := gen_random_uuid();
      update daymark_private.google_grants set lease=lease_key,lease_until=now()+interval '3 minutes',attempted_at=now()
        where user_id=p_owner and service=p_service;
      return jsonb_build_object('status','ok','lease',lease_key,'sealed',grant_row.sealed);
    else null;
  end case;

  if grant_row.lease is null or grant_row.lease_until < now() or grant_row.lease::text is distinct from p_data->>'lease' then
    raise exception 'expired synchronization lease' using errcode = '42501';
  end if;
  case p_action
    when 'finish' then
      update daymark_private.google_grants set lease=null,lease_until=null,
        sealed=coalesce(p_data->>'sealed',sealed),
        reconnect=coalesce((p_data->>'reconnect')::boolean,false),
        synced_at=case when (p_data->>'ok')::boolean then now() else synced_at end
        where user_id=p_owner and service=p_service;
      return '{}'::jsonb;
    when 'cursor' then
      return (select to_jsonb(c) from daymark_private.google_cursors c where user_id=p_owner and service=p_service and collection=collection_id);
    when 'checkpoint' then
      insert into daymark_private.google_cursors values(p_owner,p_service,collection_id,p_data->>'cursor',p_data->>'label',(p_data->>'writable')::boolean)
        on conflict (user_id,service,collection) do update set cursor=excluded.cursor,label=excluded.label,writable=excluded.writable;
      return '{}'::jsonb;
    when 'missing' then
      return coalesce((select jsonb_agg(l.external_id) from daymark_private.google_links l where l.user_id=p_owner and l.service=p_service
        and l.collection=collection_id and not l.remote_deleted and not (p_data->'seen' ? l.external_id)), '[]'::jsonb);
    when 'pending' then
      return coalesce((select jsonb_agg(to_jsonb(p)) from (
        select r.id,r.payload,r.version,r.deleted_at,l.etag,l.external_id,l.remote_snapshot
        from daymark_private.google_links l join public.workspace_records r on r.user_id=l.user_id and r.id=l.local_id
        where l.user_id=p_owner and l.service=p_service and l.collection=collection_id
          and l.synchronized_version <> r.version and not l.conflicted and not l.remote_deleted
          and not coalesce(r.payload->>'readOnly' = 'true',false)
        order by r.updated_at,r.id limit 100
      ) p), '[]'::jsonb);
    when 'pushed' then
      update daymark_private.google_links set synchronized_version=(p_data->>'version')::integer,etag=remote_etag,
        remote_deleted=remote_gone,remote_snapshot=remote_payload
        where user_id=p_owner and service=p_service and collection=collection_id and external_id=external_id_value;
      return '{}'::jsonb;
    when 'incoming' then
      select * into link_row from daymark_private.google_links where user_id=p_owner and service=p_service
        and collection=collection_id and external_id=external_id_value;
      if link_row.local_id is null and remote_gone then return '{}'::jsonb; end if;
      if not remote_gone and (jsonb_typeof(remote_payload) is distinct from 'object' or octet_length(remote_payload::text) > 100000) then
        raise exception 'invalid incoming record' using errcode = '22023';
      end if;
      id_value := coalesce(link_row.local_id,gen_random_uuid());
      select * into local_row from public.workspace_records where user_id=p_owner and id=id_value;
      if p_service = 'tasks' and nullif(p_data->>'parent','') is not null and not remote_gone then
        select local_id into relation_id from daymark_private.google_links where user_id=p_owner and service=p_service
          and collection=collection_id and external_id=p_data->>'parent' and not remote_deleted;
        if relation_id is not null then remote_payload := remote_payload || jsonb_build_object('parentId',relation_id); end if;
      end if;
      if link_row.local_id is not null and link_row.remote_deleted = remote_gone and link_row.remote_snapshot is not distinct from remote_payload then
        update daymark_private.google_links set etag=remote_etag where user_id=p_owner and service=p_service and collection=collection_id and external_id=external_id_value;
        return '{}'::jsonb;
      end if;
      if link_row.local_id is not null and (link_row.conflicted or local_row.version <> link_row.synchronized_version) and
         (remote_gone <> (local_row.deleted_at is not null) or (not remote_gone and not local_row.payload @> remote_payload)) then
        update daymark_private.google_links set conflicted=true,remote_snapshot=remote_payload,etag=remote_etag,remote_deleted=remote_gone
          where user_id=p_owner and service=p_service and collection=collection_id and external_id=external_id_value;
        return jsonb_build_object('conflict',true);
      end if;
      insert into public.workspace_records(user_id,id,kind,payload,version,deleted_at)
        values(p_owner,id_value,new_kind,coalesce(remote_payload,'{}'),1,case when remote_gone then now() end)
      on conflict (user_id,id) do update set payload=case when remote_gone then workspace_records.payload else
          workspace_records.payload || excluded.payload end,version=workspace_records.version+1,updated_at=now(),
        deleted_at=excluded.deleted_at returning * into local_row;
      insert into daymark_private.google_links values(p_owner,p_service,collection_id,external_id_value,id_value,remote_etag,local_row.version,remote_payload,remote_gone,false)
        on conflict (user_id,service,collection,external_id) do update set etag=excluded.etag,synchronized_version=excluded.synchronized_version,
          remote_snapshot=excluded.remote_snapshot,remote_deleted=excluded.remote_deleted,conflicted=false;
      return '{}'::jsonb;
    else raise exception 'invalid action' using errcode = '22023';
  end case;
end;
$$;
revoke all on function public.daymark_google_edge(text,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.daymark_google_edge(text,uuid,text,jsonb) to service_role;
