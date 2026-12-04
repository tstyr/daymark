begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(1);

insert into auth.users(id) values
  ('71000000-0000-4000-8000-000000000001'), ('72000000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
do $$
declare
  deck constant uuid := '73000000-0000-4000-8000-000000000003';
  other constant uuid := '74000000-0000-4000-8000-000000000004';
  card constant uuid := '75000000-0000-4000-8000-000000000005';
  session_id constant uuid := '76000000-0000-4000-8000-000000000006';
  review constant uuid := '77000000-0000-4000-8000-000000000007';
  payload jsonb;
  batch jsonb;
  result jsonb;
begin
  batch := jsonb_build_array(
    jsonb_build_object('id',deck,'kind','studyDeck','payload','{"title":"A"}'::jsonb,'expected',0,'deleted',false,'operation',gen_random_uuid()),
    jsonb_build_object('id',card,'kind','studyCard','payload',jsonb_build_object(
      'title','Card','front','A','back','B','type','basic','studyDeckId',deck),'expected',0,'deleted',false,'operation',gen_random_uuid())
  );
  result := public.apply_study_mutations(batch);
  if result->0->>'status' <> 'applied' or result->1->>'status' <> 'applied'
    or public.apply_study_mutations(batch) <> result then raise exception 'study batch replay failed'; end if;
  perform public.apply_workspace_record(session_id,'studySession',
    jsonb_build_object('title','Synthetic session','studyDeckId',deck),0,false,gen_random_uuid());
  payload := jsonb_build_object('title','Card','studyDeckId',deck,'studyCardId',card,
    'studySessionId',session_id,'rating','good','at','2026-12-04T00:00:00Z');
  perform public.apply_workspace_record(review,'studyReview',payload,0,false,gen_random_uuid());
  begin
    perform public.apply_workspace_record(review,'studyReview',payload,1,true,gen_random_uuid());
    raise exception 'study review deletion allowed';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.apply_workspace_record(other,'studyCard',jsonb_build_object(
      'title','Broken','front','Q','back','A','type','basic','studyDeckId',other),0,false,gen_random_uuid());
    raise exception 'invalid study reference accepted';
  exception when foreign_key_violation then null;
  end;
end $$;

select set_config('request.jwt.claim.sub','72000000-0000-4000-8000-000000000002',true);
do $$
begin
  if exists (select 1 from public.workspace_records where kind like 'study%') then
    raise exception 'another account can read study records';
  end if;
end $$;
reset role;
do $$
begin
  if to_regprocedure('public.daymark_google_classroom(text,uuid,text,jsonb)') is not null or
     to_regprocedure('public.daymark_classroom_account(text,uuid,text,jsonb)') is not null or
     to_regprocedure('public.daymark_classroom_browser(text,uuid,jsonb)') is not null then
    raise exception 'retired RPC still exists';
  end if;
  if has_function_privilege('anon','public.apply_study_mutations(jsonb)','execute') then
    raise exception 'anonymous caller can apply study mutations';
  end if;
end $$;
select pass('study records, replay, references, RLS and retired RPCs');
select * from finish();
rollback;
