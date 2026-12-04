alter table public.workspace_records drop constraint workspace_records_kind_check,
  add constraint workspace_records_kind_check check (kind in ('preference','task','project','event','habit','habitLog','deadline','note','timerPreset','ambientPreset','studyDeck','studyCard','studyCardState','studyReview','studySession','studyPlan'));
create index workspace_review_updates on public.workspace_records(user_id,updated_at,id)
  where kind='studyReview';

create or replace function public.apply_workspace_record(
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
     p_kind is null or p_kind not in ('preference','task','project','event','habit','habitLog','deadline','note','timerPreset','ambientPreset','studyDeck','studyCard','studyCardState','studyReview','studySession','studyPlan') or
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
  foreach field in array array['projectId','taskId','parentId','habitId','studyDeckId','studyCardId','studySessionId','studyDeadlineId','studyNoteId'] loop
    if nullif(p_payload->>field,'') is null then continue; end if;
    ref_id := (p_payload->>field)::uuid;
    ref_kind := case field
      when 'projectId' then 'project' when 'habitId' then 'habit'
      when 'studyDeckId' then 'studyDeck' when 'studyCardId' then 'studyCard'
      when 'studySessionId' then 'studySession' when 'studyDeadlineId' then 'deadline'
      when 'studyNoteId' then 'note' else 'task' end;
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
  if p_kind = 'studyReview' and (p_deleted or current_row.id is not null) then
    raise exception 'study reviews are append-only' using errcode = '42501';
  end if;
  if not p_deleted and p_kind like 'study%' then
    if p_kind <> 'studyDeck' and nullif(p_payload->>'studyDeckId','') is null then
      raise exception 'study deck is required' using errcode = '22023';
    end if;
    if p_kind in ('studyCardState','studyReview')
      and nullif(p_payload->>'studyCardId','') is null then
      raise exception 'study card is required' using errcode = '22023';
    end if;
    if p_kind = 'studyCard' and (
      coalesce(p_payload->>'type','') not in ('basic','choice','cloze')
      or jsonb_typeof(p_payload->'front') is distinct from 'string'
      or length(btrim(p_payload->>'front')) not between 1 and 4000
      or (coalesce(p_payload->>'needsReview','false') <> 'true' and
          (jsonb_typeof(p_payload->'back') is distinct from 'string'
           or length(btrim(p_payload->>'back')) not between 1 and 4000))
    ) then raise exception 'invalid study card' using errcode = '22023'; end if;
    if p_kind = 'studyReview' and (
      nullif(p_payload->>'studySessionId','') is null
      or coalesce(p_payload->>'rating','') not in ('again','hard','good','easy')
      or jsonb_typeof(p_payload->'at') is distinct from 'string'
    ) then raise exception 'invalid study review' using errcode = '22023'; end if;
  end if;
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
-- The workspace queue sends bounded batches while retaining per-row operation IDs.
-- Invalid or conflicting entries are returned individually. Transaction errors roll back the call.
create function public.apply_study_mutations(p_rows jsonb)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  item jsonb;
  output jsonb := '[]'::jsonb;
  result jsonb;
begin
  if auth.uid() is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 32
    or octet_length(p_rows::text) > 200000 then
    raise exception 'invalid study batch' using errcode = '22023';
  end if;
  for item in select value from jsonb_array_elements(p_rows) loop
    if coalesce(item->>'kind','') not in ('studyDeck','studyCard','studyCardState','studyReview','studySession','studyPlan') then
      raise exception 'invalid study kind' using errcode = '22023';
    end if;
    begin
      result := public.apply_workspace_record(
        (item->>'id')::uuid,item->>'kind',item->'payload',(item->>'expected')::integer,
        (item->>'deleted')::boolean,(item->>'operation')::uuid
      );
    exception when data_exception or foreign_key_violation or unique_violation or check_violation or insufficient_privilege then
      result := jsonb_build_object('status','conflict','record',null);
    end;
    output := output || jsonb_build_array(result);
  end loop;
  return output;
end;
$$;
revoke all on function public.apply_study_mutations(jsonb) from public,anon;
grant execute on function public.apply_study_mutations(jsonb) to authenticated;
notify pgrst, 'reload schema';
