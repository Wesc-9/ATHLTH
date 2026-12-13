begin;
insert into auth.users(id) values ('ed130000-0000-0000-0000-000000000001'),('ed130000-0000-0000-0000-000000000002'),('ed130000-0000-0000-0000-000000000003'),('ed130000-0000-0000-0000-000000000004');
insert into public.profiles(id) select id from auth.users where id::text like 'ed130000-%' on conflict(id) do nothing;
insert into public.profile_follows(follower_id,following_id) values
 ('ed130000-0000-0000-0000-000000000001','ed130000-0000-0000-0000-000000000002'),('ed130000-0000-0000-0000-000000000002','ed130000-0000-0000-0000-000000000001'),
 ('ed130000-0000-0000-0000-000000000001','ed130000-0000-0000-0000-000000000003'),('ed130000-0000-0000-0000-000000000003','ed130000-0000-0000-0000-000000000001');
set local role authenticated;
set local request.jwt.claim.sub='ed130000-0000-0000-0000-000000000001';
select public.create_planned_group_workout_lobby('ed130000-0000-0000-0000-000000000011',jsonb_build_object('participationMode','physical','workout',jsonb_build_object('id','ED130000-0000-0000-0000-000000000011','plannedGroupLobbyID','ED130000-0000-0000-0000-000000000011','title','Group test','kind','strength','exercises','[]'::jsonb,'scheduledStart',now()+interval '1 day','allowInviteeExercises',true)),'Owner',null,'[{"id":"ed130000-0000-0000-0000-000000000002"},{"id":"ed130000-0000-0000-0000-000000000003"}]');
set local request.jwt.claim.sub='ed130000-0000-0000-0000-000000000003';
do $$ begin begin perform public.save_planned_group_recipe('ed130000-0000-0000-0000-000000000011',0,'{"id":"ed130000-0000-0000-0000-000000000011","title":"Pending","kind":"strength","exercises":[]}');raise exception 'Pending guest allowed';exception when insufficient_privilege then null;end;end $$;
set local request.jwt.claim.sub='ed130000-0000-0000-0000-000000000002';
update public.social_workout_participants set state='accepted' where session_id='ed130000-0000-0000-0000-000000000011' and user_id=auth.uid();
do $$ declare r integer; begin
r:=public.save_planned_group_recipe('ed130000-0000-0000-0000-000000000011',0,'{"id":"ED130000-0000-0000-0000-000000000011","title":"Guest edit","kind":"strength","exercises":[],"scheduledStart":"bad","gearIDs":["private"]}');
if r<>1 then raise exception 'Revision failed'; end if;
if exists(select 1 from public.social_workout_sessions where id='ed130000-0000-0000-0000-000000000011' and (title<>'Guest edit' or invite_payload#>>'{workout,scheduledStart}'='bad' or (invite_payload->'workout')?'gearIDs')) then raise exception 'Recipe merge failed'; end if;
begin perform public.save_planned_group_recipe('ed130000-0000-0000-0000-000000000011',0,'{"id":"ed130000-0000-0000-0000-000000000011","title":"Stale","kind":"strength","exercises":[]}');raise exception 'Stale edit accepted';exception when serialization_failure then null;end;
begin perform public.save_planned_group_recipe('ed130000-0000-0000-0000-000000000011',1,'{"id":"ed130000-0000-0000-0000-000000000011","title":"Invalid","kind":"nonsense","exercises":[]}');raise exception 'Invalid recipe accepted';exception when invalid_parameter_value then null;end;
begin perform public.set_planned_group_ready('ed130000-0000-0000-0000-000000000011',0,'iphone');raise exception 'Stale ready accepted';exception when serialization_failure then null;end;
if not public.set_planned_group_ready('ed130000-0000-0000-0000-000000000011',1,'iphone') then raise exception 'Ready failed';end if;
end $$;
set local request.jwt.claim.sub='ed130000-0000-0000-0000-000000000001';
do $$ begin
begin perform public.save_planned_group_recipe('ed130000-0000-0000-0000-000000000011',1,'{"id":"ed130000-0000-0000-0000-000000000011","title":"Ready edit","kind":"strength","exercises":[]}');raise exception 'Edit while ready allowed';exception when object_not_in_prerequisite_state then null;end;
begin update public.social_workout_sessions set invite_payload=jsonb_set(invite_payload,'{workout,title}','"Bypass"') where id='ed130000-0000-0000-0000-000000000011';raise exception 'Direct overwrite allowed';exception when insufficient_privilege then null;end;
if not public.enable_planned_group_independent_start('ed130000-0000-0000-0000-000000000011',1) then raise exception 'Independent start flag failed';end if;
if not exists(select 1 from public.social_workout_sessions where id='ed130000-0000-0000-0000-000000000011' and invite_payload->>'groupRecipeRevision'='1' and invite_payload->>'startIndependently'='true' and invite_payload#>>'{workout,title}'='Guest edit') then raise exception 'Independent start changed recipe';end if;
end $$;
set local request.jwt.claim.sub='ed130000-0000-0000-0000-000000000004';
do $$ begin begin perform public.save_planned_group_recipe('ed130000-0000-0000-0000-000000000011',1,'{"id":"ed130000-0000-0000-0000-000000000011","title":"Outsider","kind":"strength","exercises":[]}');raise exception 'Outsider allowed';exception when insufficient_privilege then null;end;end $$;
reset role;
select 'group collaboration tests passed' as result;
rollback;
