begin;
insert into auth.users(id) values ('30040000-0000-0000-0000-000000000001'),('30040000-0000-0000-0000-000000000002'),('30040000-0000-0000-0000-000000000003');
insert into public.profiles(id) values ('30040000-0000-0000-0000-000000000001'),('30040000-0000-0000-0000-000000000002'),('30040000-0000-0000-0000-000000000003') on conflict(id) do nothing;
insert into public.social_workout_draft_lobbies(source_workout_id,owner_id,partner_id,edit_mode,participation_mode,workout_snapshot) values
('30040000-0000-0000-0000-000000000011','30040000-0000-0000-0000-000000000001','30040000-0000-0000-0000-000000000002','collaborative','physical','{"id":"30040000-0000-0000-0000-000000000011","kind":"running","title":"Run","meetingPoint":{"name":"Gym","latitude":63.4,"longitude":10.4}}'),
('30040000-0000-0000-0000-000000000012','30040000-0000-0000-0000-000000000001','30040000-0000-0000-0000-000000000002','collaborative','remote','{"id":"30040000-0000-0000-0000-000000000012","kind":"running","title":"Remote","meetingPoint":{"latitude":63.4,"longitude":10.4}}');
set local role authenticated;
set local request.jwt.claim.sub='30040000-0000-0000-0000-000000000001';
insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000011',auth.uid(),1);
do $$ begin
 begin insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000012',auth.uid(),1); raise exception 'Remote check-in allowed'; exception when insufficient_privilege then null; end;
 begin insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000011','30040000-0000-0000-0000-000000000002',1); raise exception 'Impersonation allowed'; exception when insufficient_privilege then null; end;
end $$;
-- Exercise-only revisions preserve the current check-in.
select public.update_social_workout_draft('30040000-0000-0000-0000-000000000011',1,
'{"id":"30040000-0000-0000-0000-000000000011","kind":"running","title":"Revised","meetingPoint":{"name":"Gym","latitude":63.4,"longitude":10.4}}');
do $ begin
 if not exists(select 1 from public.social_workout_room_checkins where source_workout_id='30040000-0000-0000-0000-000000000011') then raise exception 'Unrelated edit erased check-in'; end if;
end $;
-- Moving the point invalidates the old generation.
select public.update_social_workout_draft('30040000-0000-0000-0000-000000000011',2,
'{"id":"30040000-0000-0000-0000-000000000011","kind":"running","title":"Revised","meetingPoint":{"name":"Gym","latitude":63.41,"longitude":10.4}}');
do $ begin
 if exists(select 1 from public.social_workout_room_checkins where source_workout_id='30040000-0000-0000-0000-000000000011') then raise exception 'Old meeting check-in still visible'; end if;
 begin insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000011',auth.uid(),1); raise exception 'Old meeting generation accepted'; exception when insufficient_privilege or unique_violation then null; end;
end $;
insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000011',auth.uid(),2);
set local request.jwt.claim.sub='30040000-0000-0000-0000-000000000002';
do $$ begin
 if exists(select 1 from public.social_workout_room_checkins) then raise exception 'Unaccepted guest read check-in'; end if;
 begin insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000011',auth.uid(),1); raise exception 'Unaccepted guest checked in'; exception when insufficient_privilege then null; end;
end $$;
set local request.jwt.claim.sub='30040000-0000-0000-0000-000000000003';
do $$ begin
 if exists(select 1 from public.social_workout_room_checkins) then raise exception 'Check-in leaked'; end if;
 begin insert into public.social_workout_room_checkins(source_workout_id,user_id,revision) values('30040000-0000-0000-0000-000000000011',auth.uid(),1); raise exception 'Outsider checked in'; exception when insufficient_privilege then null; end;
end $$;
reset role;
-- An approved shared plan may start independently while its second,
-- execution-room invitation is still pending; synchronized start cannot.
insert into public.profile_follows(follower_id,following_id) values
('30040000-0000-0000-0000-000000000001','30040000-0000-0000-0000-000000000002'),
('30040000-0000-0000-0000-000000000002','30040000-0000-0000-0000-000000000001') on conflict do nothing;
set local role authenticated;
set local request.jwt.claim.sub='30040000-0000-0000-0000-000000000001';
select public.approve_social_workout_draft('30040000-0000-0000-0000-000000000012',1);
-- The guest has not yet accepted or approved the original invitation.
select public.open_approved_shared_workout_lobby(
 '30040000-0000-0000-0000-000000000012',
 '{"workout":{"id":"30040000-0000-0000-0000-000000000012"},"participationMode":"remote","startIndependently":true}',
 'Host',null,'30040000-0000-0000-0000-000000000002','Guest',null);
do $test$
declare sid uuid;
begin
 select id into strict sid from public.social_workout_sessions
 where lower(invite_payload #>> '{workout,id}')='30040000-0000-0000-0000-000000000012';
 update public.social_workout_participants set ready_at=now(),capture_device='iphone'
 where session_id=sid and user_id=auth.uid();
 begin
   perform public.schedule_social_workout_start(sid,3);
   raise exception 'TEST FAILED: synchronized start allowed with pending guest';
 exception when raise_exception then
   if SQLERRM like 'TEST FAILED:%' then raise; end if;
 end;
 perform public.schedule_social_workout_independent_start(sid);
 if not exists(select 1 from public.social_workout_sessions where id=sid and coordinated_start_at is not null)
 or not exists(select 1 from public.social_workout_participants where session_id=sid
               and user_id='30040000-0000-0000-0000-000000000002'
               and state='invited' and workout_started_at is null) then
   raise exception 'Independent start lost pending guest or failed to schedule';
 end if;
end
$test$;
-- Accepting the technical room alone never authorizes guest recording.
set local request.jwt.claim.sub='30040000-0000-0000-0000-000000000002';
do $guesttest$
declare sid uuid;
begin
 select id into strict sid from public.social_workout_sessions
 where lower(invite_payload #>> '{workout,id}')='30040000-0000-0000-0000-000000000012';
 update public.social_workout_participants set state='accepted'
 where session_id=sid and user_id=auth.uid();
 begin
   update public.social_workout_participants set ready_at=now(),capture_device='iphone'
   where session_id=sid and user_id=auth.uid();
   raise exception 'TEST FAILED: guest ready before accepting and approving recipe';
 exception when insufficient_privilege then null; end;
end
$guesttest$;
reset role;
rollback;
select 'Private physical check-in and independent start guards passed' as result;
