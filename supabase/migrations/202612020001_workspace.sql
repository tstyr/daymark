create schema if not exists daymark_private;
revoke all on schema daymark_private from public, anon, authenticated, service_role;

create table public.workspace_records (
  user_id uuid not null references auth.users(id) on delete cascade,
  id uuid not null,
  kind text not null check (kind in ('preference','task','project','event','habit','habitLog','deadline','note','timerPreset','ambientPreset')),
  payload jsonb not null check (jsonb_typeof(payload) = 'object' and octet_length(payload::text) <= 131072),
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id)
);
create index workspace_kind on public.workspace_records (user_id, kind, id);
alter table public.workspace_records enable row level security;
revoke all on public.workspace_records from public, anon, authenticated;
grant select on public.workspace_records to authenticated;
create policy workspace_select on public.workspace_records for select to authenticated
  using ((select auth.uid()) = user_id);

create table daymark_private.mutations (
  user_id uuid not null references auth.users(id) on delete cascade,
  operation uuid not null,
  request jsonb not null,
  result jsonb not null,
  primary key (user_id, operation)
);

create table public.note_revisions (
  user_id uuid not null,
  note_id uuid not null,
  version integer not null,
  payload jsonb not null,
  recorded_at timestamptz not null default now(),
  primary key (user_id, note_id, version),
  foreign key (user_id, note_id) references public.workspace_records(user_id,id) on delete cascade
);
alter table public.note_revisions enable row level security;
revoke all on public.note_revisions from public, anon, authenticated;
grant select on public.note_revisions to authenticated;
create policy revision_select on public.note_revisions for select to authenticated
  using ((select auth.uid()) = user_id);

create function public.apply_workspace_record(
  p_id uuid, p_kind text, p_payload jsonb, p_expected integer, p_deleted boolean, p_operation uuid
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  current_row public.workspace_records%rowtype;
  existing_request jsonb;
  request_data jsonb;
  result_data jsonb;
  field text;
  ref_kind text;
  ref_id uuid;
begin
  if actor is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_id is null or p_operation is null or p_expected is null or p_expected < 0 or p_deleted is null or
     p_kind is null or p_kind not in ('preference','task','project','event','habit','habitLog','deadline','note','timerPreset','ambientPreset') or
     jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text) > 131072 then
    raise exception 'invalid record' using errcode = '22023';
  end if;
  request_data := jsonb_build_array(p_id,p_kind,p_payload,p_expected,p_deleted);
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 4187));
  select request,result into existing_request,result_data from daymark_private.mutations
    where user_id = actor and operation = p_operation;
  if found then
    if existing_request <> request_data then raise exception 'operation already used' using errcode = '22023'; end if;
    return result_data;
  end if;
  select * into current_row from public.workspace_records where user_id = actor and id = p_id;
  if coalesce(current_row.version,0) <> p_expected or (current_row.id is not null and current_row.kind <> p_kind) then
    return jsonb_build_object('status','conflict','record',case when current_row.id is not null then to_jsonb(current_row) else null end);
  end if;
  if p_kind not in ('preference','habitLog') and (jsonb_typeof(p_payload->'title') is distinct from 'string' or
     length(btrim(p_payload->>'title')) not between 1 and 240) then
    raise exception 'invalid title' using errcode = '22023';
  end if;
  if current_row.payload->>'readOnly' = 'true' and
    (p_deleted or (current_row.payload - array['archived','position','priority','estimate','tags','projectId']) <>
      (p_payload - array['archived','position','priority','estimate','tags','projectId'])) then
    raise exception 'read-only remote record' using errcode = '42501';
  end if;
  if current_row.id is not null and (
    current_row.payload->'readOnly' is distinct from p_payload->'readOnly' or
    current_row.payload->'externalId' is distinct from p_payload->'externalId'
  ) then raise exception 'provider fields are owned by the server' using errcode = '42501'; end if;
  if current_row.id is null and (p_payload ? 'readOnly' or p_payload ? 'externalId') then
    raise exception 'provider fields are owned by the server' using errcode = '42501';
  end if;
  if p_kind = 'preference' and p_id <> '5acabea6-a926-493e-a3b7-23d192016da0' then
    raise exception 'invalid preferences id' using errcode = '22023';
  end if;
  foreach field in array array['projectId','taskId','parentId','habitId'] loop
    if nullif(p_payload->>field,'') is null then continue; end if;
    ref_id := (p_payload->>field)::uuid;
    ref_kind := case field when 'projectId' then 'project' when 'habitId' then 'habit' else 'task' end;
    if ref_id = p_id or not exists (select 1 from public.workspace_records
      where user_id = actor and id = ref_id and kind = ref_kind) then
      raise exception 'invalid record reference' using errcode = '23503';
    end if;
    if field = 'parentId' and exists (
      with recursive parents as (
        select id,payload from public.workspace_records where user_id = actor and id = ref_id
        union
        select w.id,w.payload from public.workspace_records w join parents p on w.id::text = p.payload->>'parentId'
          where w.user_id = actor
      ) select 1 from parents where id = p_id
    ) then raise exception 'cyclic task reference' using errcode = '23503'; end if;
  end loop;
  if p_kind = 'event' then
    if p_payload->>'start' is null or p_payload->>'end' is null then
      raise exception 'event dates required' using errcode = '22023';
    end if;
    if p_payload->>'allDay' = 'true' then
      if (p_payload->>'end')::date <= (p_payload->>'start')::date then
        raise exception 'invalid all-day range' using errcode = '22023';
      end if;
    elsif (p_payload->>'end')::timestamptz <= (p_payload->>'start')::timestamptz then
      raise exception 'invalid event range' using errcode = '22023';
    end if;
  end if;
  if p_kind = 'habitLog' then
    if p_payload->>'habitId' is null or p_payload->>'date' is null
      or not ((p_payload->>'date') ~ '^\d{4}-\d{2}-\d{2}$') then
      raise exception 'invalid habit log' using errcode = '22023';
    end if;
    perform (p_payload->>'date')::date;
  end if;
  if p_kind = 'note' and current_row.id is not null then
    insert into public.note_revisions(user_id,note_id,version,payload)
      values(actor,p_id,current_row.version,current_row.payload);
  end if;
  insert into public.workspace_records(user_id,id,kind,payload,version,deleted_at)
    values(actor,p_id,p_kind,p_payload,p_expected+1,case when p_deleted then now() end)
    on conflict (user_id,id) do update set payload = excluded.payload, version = excluded.version,
      deleted_at = excluded.deleted_at, updated_at = now()
    returning * into current_row;
  result_data := jsonb_build_object('status','applied','record',to_jsonb(current_row));
  insert into daymark_private.mutations values(actor,p_operation,request_data,result_data);
  return result_data;
end;
$$;
revoke all on function public.apply_workspace_record(uuid,text,jsonb,integer,boolean,uuid) from public,anon;
grant execute on function public.apply_workspace_record(uuid,text,jsonb,integer,boolean,uuid) to authenticated;

create unique index habit_log_daily on public.workspace_records
  (user_id, (payload->>'habitId'), (payload->>'date'))
  where kind = 'habitLog' and deleted_at is null;

alter publication supabase_realtime add table public.workspace_records;
