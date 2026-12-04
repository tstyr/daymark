create table public.active_timers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  session_id uuid not null,
  version integer not null,
  state text not null check (state in ('running','paused','ended')),
  mode text not null check (mode in ('pomodoro','stopwatch','countdown','flowtime')),
  phase text not null check (phase in ('work','shortBreak','longBreak')),
  interval_no integer not null,
  cycle integer not null,
  duration_seconds integer,
  elapsed_seconds integer not null,
  anchor timestamptz not null,
  started_at timestamptz not null,
  config jsonb not null,
  laps integer[] not null default '{}',
  task_id uuid,
  project_id uuid,
  foreign key (user_id, task_id) references public.workspace_records(user_id,id),
  foreign key (user_id, project_id) references public.workspace_records(user_id,id)
);
create table public.focus_sessions (
  user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null,
  interval_no integer not null,
  mode text not null,
  phase text not null,
  started_at timestamptz not null,
  ended_at timestamptz not null,
  seconds integer not null check (seconds > 0),
  completed boolean not null,
  task_id uuid,
  project_id uuid,
  primary key (user_id,session_id,interval_no),
  foreign key (user_id, task_id) references public.workspace_records(user_id,id),
  foreign key (user_id, project_id) references public.workspace_records(user_id,id)
);
create index focus_sessions_date on public.focus_sessions(user_id,ended_at desc);
alter table public.active_timers enable row level security;
alter table public.focus_sessions enable row level security;
revoke all on public.active_timers, public.focus_sessions from public,anon,authenticated;
grant select on public.active_timers, public.focus_sessions to authenticated;
create policy timer_select on public.active_timers for select to authenticated using ((select auth.uid()) = user_id);
create policy focus_select on public.focus_sessions for select to authenticated using ((select auth.uid()) = user_id);
alter publication supabase_realtime add table public.active_timers, public.focus_sessions;

create table daymark_private.timer_commands (
  user_id uuid not null references auth.users(id) on delete cascade,
  operation uuid not null,
  request jsonb not null,
  primary key (user_id, operation)
);

create function public.read_focus_timer()
returns jsonb language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'timer',(select to_jsonb(t) from public.active_timers t where t.user_id = auth.uid()),
    'server_time',now()
  )
$$;
revoke all on function public.read_focus_timer() from public,anon;
grant execute on function public.read_focus_timer() to authenticated;

create function public.command_focus_timer(
  p_command text, p_expected integer, p_operation uuid, p_options jsonb default '{}'
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  t public.active_timers%rowtype;
  moment timestamptz;
  elapsed integer;
  full_phase boolean;
  current_mode text;
  settings jsonb;
  selected_task uuid;
  selected_project uuid;
  request_data jsonb;
  previous_request jsonb;
  status text := 'applied';
  field text;
begin
  if actor is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_expected is null or p_expected < 0 or p_operation is null or jsonb_typeof(p_options) is distinct from 'object'
    or p_command is null or p_command not in ('start','pause','resume','lap','end','advance','reset') then
    raise exception 'invalid timer command' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text,4188));
  moment := clock_timestamp();
  select * into t from public.active_timers where user_id = actor;
  request_data := jsonb_build_array(p_command,p_expected,p_options);
  select request into previous_request from daymark_private.timer_commands where user_id = actor and operation = p_operation;
  if found then
    if previous_request <> request_data then raise exception 'operation already used' using errcode = '22023'; end if;
    return jsonb_build_object('status','applied','timer',to_jsonb(t),'server_time',moment);
  end if;
  if coalesce(t.version,0) <> p_expected then
    return jsonb_build_object('status','conflict','timer',case when t.user_id is not null then to_jsonb(t) end,'server_time',moment);
  end if;
  if p_command = 'start' and (t.state is null or t.state = 'ended') then
    current_mode := p_options->>'mode';
    if current_mode is null or current_mode not in ('pomodoro','stopwatch','countdown','flowtime') then
      raise exception 'invalid mode' using errcode = '22023';
    end if;
    settings := jsonb_build_object('work',1500,'short',300,'long',900,'rounds',4,'countdown',1500,'autoBreak',false,'autoWork',false) || (p_options - 'mode' - 'taskId' - 'projectId');
    foreach field in array array['work','short','long','countdown','rounds'] loop
      if jsonb_typeof(settings->field) is distinct from 'number' or
         (settings->>field)::integer not between 1 and (case when field = 'rounds' then 20 else 86400 end) then
        raise exception 'invalid duration' using errcode = '22023';
      end if;
    end loop;
    foreach field in array array['autoBreak','autoWork'] loop
      if jsonb_typeof(settings->field) is distinct from 'boolean' then raise exception 'invalid option' using errcode = '22023'; end if;
    end loop;
    selected_task := nullif(p_options->>'taskId','')::uuid;
    selected_project := nullif(p_options->>'projectId','')::uuid;
    if selected_task is not null and not exists(select 1 from public.workspace_records where user_id = actor and id = selected_task and kind = 'task' and deleted_at is null) then
      raise exception 'invalid task' using errcode = '23503';
    end if;
    if selected_project is not null and not exists(select 1 from public.workspace_records where user_id = actor and id = selected_project and kind = 'project' and deleted_at is null) then
      raise exception 'invalid project' using errcode = '23503';
    end if;
    insert into public.active_timers(user_id,session_id,version,state,mode,phase,interval_no,cycle,duration_seconds,elapsed_seconds,anchor,started_at,config,task_id,project_id)
    values(actor,gen_random_uuid(),p_expected+1,'running',current_mode,'work',0,0,
      case current_mode when 'pomodoro' then (settings->>'work')::integer when 'countdown' then (settings->>'countdown')::integer end,
      0,moment,moment,settings,selected_task,selected_project)
    on conflict (user_id) do update set session_id=excluded.session_id,version=excluded.version,state=excluded.state,mode=excluded.mode,
      phase=excluded.phase,interval_no=0,cycle=0,duration_seconds=excluded.duration_seconds,elapsed_seconds=0,
      anchor=excluded.anchor,started_at=excluded.started_at,config=excluded.config,laps='{}',task_id=excluded.task_id,project_id=excluded.project_id
    returning * into t;
  elsif t.user_id is null or t.state = 'ended' then
    status := 'conflict';
  else
    elapsed := least(2147483647, t.elapsed_seconds::bigint + case when t.state = 'running' then greatest(0, floor(extract(epoch from moment - t.anchor)))::bigint else 0 end);
    full_phase := t.duration_seconds is not null and elapsed >= t.duration_seconds;
    elapsed := least(elapsed, coalesce(t.duration_seconds,elapsed));
    if p_command = 'pause' and t.state = 'running' then
      t.state := 'paused'; t.elapsed_seconds := elapsed; t.anchor := moment;
    elsif p_command = 'resume' and t.state = 'paused' then
      t.state := 'running'; t.anchor := moment;
    elsif p_command = 'lap' and t.mode = 'stopwatch' and t.state = 'running' and cardinality(t.laps) < 200 then
      t.laps := array_append(t.laps,elapsed);
    elsif p_command = 'reset' then
      t.elapsed_seconds := 0; t.laps := '{}'; t.anchor := moment; t.started_at := moment;
    elsif p_command = 'end' or (p_command = 'advance' and full_phase and t.state = 'running') then
      if elapsed > 0 then
        insert into public.focus_sessions values(actor,t.session_id,t.interval_no,t.mode,t.phase,t.started_at,moment,elapsed,full_phase,t.task_id,t.project_id)
          on conflict do nothing;
      end if;
      if p_command = 'advance' and t.mode = 'pomodoro' then
        if t.phase = 'work' then
          t.cycle := t.cycle + 1;
          if t.cycle % (t.config->>'rounds')::integer = 0 then
            t.phase := 'longBreak'; t.duration_seconds := (t.config->>'long')::integer;
          else
            t.phase := 'shortBreak'; t.duration_seconds := (t.config->>'short')::integer;
          end if;
          t.state := case when (t.config->>'autoBreak')::boolean then 'running' else 'paused' end;
        else
          t.phase := 'work'; t.duration_seconds := (t.config->>'work')::integer;
          t.state := case when (t.config->>'autoWork')::boolean then 'running' else 'paused' end;
        end if;
        t.interval_no := t.interval_no + 1; t.elapsed_seconds := 0; t.anchor := moment; t.started_at := moment;
      else
        t.state := 'ended'; t.elapsed_seconds := elapsed; t.anchor := moment;
      end if;
    else
      status := 'conflict';
    end if;
    if status = 'applied' then
      t.version := t.version + 1;
      update public.active_timers set version=t.version,state=t.state,phase=t.phase,interval_no=t.interval_no,cycle=t.cycle,
        duration_seconds=t.duration_seconds,elapsed_seconds=t.elapsed_seconds,anchor=t.anchor,started_at=t.started_at,laps=t.laps
        where user_id = actor;
    end if;
  end if;
  if status = 'applied' then insert into daymark_private.timer_commands values(actor,p_operation,request_data); end if;
  return jsonb_build_object('status',status,'timer',case when t.user_id is not null then to_jsonb(t) end,'server_time',moment);
end;
$$;
revoke all on function public.command_focus_timer(text,integer,uuid,jsonb) from public,anon;
grant execute on function public.command_focus_timer(text,integer,uuid,jsonb) to authenticated;
