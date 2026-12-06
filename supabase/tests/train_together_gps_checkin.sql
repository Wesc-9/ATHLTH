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
rollback;
select 'Private physical check-in guards passed' as result;
