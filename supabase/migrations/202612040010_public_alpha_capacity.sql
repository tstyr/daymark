create index workspace_kind_updates
  on public.workspace_records(user_id,kind,updated_at,id);

create function public.workspace_sync_time()
returns timestamptz language sql stable set search_path = '' as $$
  select statement_timestamp();
$$;
revoke all on function public.workspace_sync_time() from public, anon;
grant execute on function public.workspace_sync_time() to authenticated;

create table daymark_private.workspace_limits (
  singleton boolean primary key default true check (singleton),
  max_records integer not null default 20000 check (max_records > 0),
  max_payload_bytes bigint not null default 33554432 check (max_payload_bytes > 0)
);
insert into daymark_private.workspace_limits default values;

create table daymark_private.workspace_usage (
  user_id uuid primary key references auth.users(id) on delete cascade,
  records integer not null check (records >= 0),
  payload_bytes bigint not null check (payload_bytes >= 0)
);
revoke all on daymark_private.workspace_limits, daymark_private.workspace_usage
  from public, anon, authenticated, service_role;

create function daymark_private.track_workspace_usage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  records_delta integer := 0;
  bytes_delta bigint := 0;
  usage daymark_private.workspace_usage%rowtype;
  limits daymark_private.workspace_limits%rowtype;
begin
  if tg_op = 'DELETE' then
    update daymark_private.workspace_usage
      set records = records - 1,
          payload_bytes = payload_bytes - octet_length(old.payload::text)
      where user_id = old.user_id;
    return null;
  end if;
  if tg_op = 'INSERT' then
    records_delta := 1;
    bytes_delta := octet_length(new.payload::text);
  else
    if new.user_id <> old.user_id then
      raise exception 'workspace owner cannot change' using errcode = '23514';
    end if;
    bytes_delta := octet_length(new.payload::text) - octet_length(old.payload::text);
  end if;
  if records_delta <> 0 then
    insert into daymark_private.workspace_usage(user_id, records, payload_bytes)
      values(new.user_id, records_delta, bytes_delta)
      on conflict (user_id) do update
      set records = workspace_usage.records + excluded.records,
          payload_bytes = workspace_usage.payload_bytes + excluded.payload_bytes
      returning * into strict usage;
  elsif bytes_delta <> 0 then
    update daymark_private.workspace_usage
      set payload_bytes = payload_bytes + bytes_delta where user_id = new.user_id
      returning * into strict usage;
  else
    return null;
  end if;
  select * into strict limits from daymark_private.workspace_limits;
  if (records_delta > 0 and usage.records > limits.max_records) or
     (bytes_delta > 0 and usage.payload_bytes > limits.max_payload_bytes) then
    raise exception 'workspace storage quota reached' using errcode = '23514';
  end if;
  return null;
end;
$$;
revoke all on function daymark_private.track_workspace_usage() from public;
-- Keep the initial totals and accounting trigger atomic in SQL runners
-- that apply statements individually.
do $$
begin
  lock table public.workspace_records in share row exclusive mode;
  insert into daymark_private.workspace_usage(user_id, records, payload_bytes)
    select user_id, count(*), sum(octet_length(payload::text))
    from public.workspace_records group by user_id;
  create trigger workspace_usage_changed after insert or update or delete
    on public.workspace_records for each row
    execute function daymark_private.track_workspace_usage();
end;
$$;
notify pgrst, 'reload schema';
