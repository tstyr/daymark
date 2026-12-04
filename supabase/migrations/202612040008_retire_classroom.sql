-- Convert only known imports. Keep task IDs, titles, deadlines and completion.
update public.workspace_records r
set payload = (
  case when r.payload ? 'classroomCourse' or exists (
    select 1 from daymark_private.google_links l where l.user_id=r.user_id
      and l.local_id=r.id and l.service='classroom'
  ) then r.payload - array['externalId','readOnly'] else r.payload end
) - array['classroomCourse','classroomUrl','classroomStatus','classroomLate',
          'classroomMaterials','classroomImportUrl','classroomBrowserDueDay','showClassroomDeadline'],
    version = version + 1, updated_at = now()
where r.kind='task' and (
  r.payload ?| array['classroomCourse','classroomUrl','classroomStatus','classroomLate',
                     'classroomMaterials','classroomImportUrl','classroomBrowserDueDay','showClassroomDeadline']
  or exists (select 1 from daymark_private.google_links l where l.user_id=r.user_id
       and l.local_id=r.id and l.service='classroom')
);

-- Deleting retired local grants also removes their mapping rows via foreign keys.
-- The migration makes no requests to Google and does not revoke a shared grant.
drop function public.daymark_classroom_account(text,uuid,text,jsonb);
drop function public.daymark_google_classroom(text,uuid,text,jsonb);
drop function public.daymark_classroom_browser(text,uuid,jsonb);
drop table daymark_private.classroom_browser_grants;
delete from daymark_private.google_states where service in ('classroom','classroom-files');
delete from daymark_private.google_grants where service in ('classroom','classroom-files');
alter table daymark_private.google_states
  drop constraint google_states_service_check,
  add constraint google_states_service_check check (service in ('calendar','tasks'));
alter table daymark_private.google_grants
  drop constraint google_grants_service_check,
  add constraint google_grants_service_check check (service in ('calendar','tasks')),
  drop column classroom_subject_hash;
notify pgrst, 'reload schema';
