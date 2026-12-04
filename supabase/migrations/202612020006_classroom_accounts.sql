alter table daymark_private.google_grants add column classroom_subject_hash text;

create function public.daymark_classroom_account(p_action text,p_owner uuid,p_service text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  classroom_hash text;
  incoming_hash text := p_data->>'subjectHash';
  pdf_token text;
begin
  if p_owner is null or p_service is null or p_service not in ('classroom','classroom-files') then
    raise exception 'invalid classroom connection' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_owner::text, 4187));
  select classroom_subject_hash into classroom_hash from daymark_private.google_grants
    where user_id=p_owner and service='classroom';

  if p_action='disconnect' and p_service='classroom' then
    perform public.daymark_google_classroom('disconnect',p_owner,'classroom-files','{}');
    return public.daymark_google_classroom('disconnect',p_owner,'classroom','{}');
  end if;
  if p_action='file-access' and p_service='classroom-files' then
    if public.daymark_google_classroom('attachment',p_owner,'classroom',p_data) is distinct from 'true'::jsonb then
      return '{"status":"missing"}'::jsonb;
    end if;
    select sealed into pdf_token from daymark_private.google_grants
      where user_id=p_owner and service=p_service and not reconnect and classroom_subject_hash=classroom_hash;
    return jsonb_build_object('status','ok','sealed',pdf_token);
  end if;
  if p_action<>'store' or incoming_hash is null or incoming_hash !~ '^[a-zA-Z0-9_-]{43}$' then
    raise exception 'invalid classroom account action' using errcode = '22023';
  end if;

  if p_service='classroom-files' and (
    classroom_hash is distinct from incoming_hash or
    not exists (select from daymark_private.google_grants where user_id=p_owner and service='classroom' and not reconnect)
  ) then
    return '{"status":"mismatch"}'::jsonb;
  end if;
  if p_service='classroom' and classroom_hash is distinct from incoming_hash then
    perform public.daymark_google_classroom('disconnect',p_owner,'classroom-files','{}');
    perform public.daymark_google_classroom('disconnect',p_owner,'classroom','{}');
  end if;
  perform public.daymark_google_classroom('store',p_owner,p_service,p_data);
  update daymark_private.google_grants set classroom_subject_hash=incoming_hash where user_id=p_owner and service=p_service;
  return '{"status":"ok"}'::jsonb;
end;
$$;
revoke all on function public.daymark_classroom_account(text,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.daymark_classroom_account(text,uuid,text,jsonb) to service_role;
notify pgrst, 'reload schema';
