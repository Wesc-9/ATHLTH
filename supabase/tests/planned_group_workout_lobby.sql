-- All fixtures roll back. No real users or persistent invitations.
begin;
insert into auth.users(id) values
 ('ed120000-0000-0000-0000-000000000001'),('ed120000-0000-0000-0000-000000000002'),
 ('ed120000-0000-0000-0000-000000000003'),('ed120000-0000-0000-0000-000000000004');
insert into public.profiles(id) select id from auth.users where id in
 ('ed120000-0000-0000-0000-000000000001','ed120000-0000-0000-0000-000000000002','ed120000-0000-0000-0000-000000000003','ed120000-0000-0000-0000-000000000004') on conflict(id) do nothing;
insert into public.profile_follows(follower_id,following_id) values
 ('ed120000-0000-0000-0000-000000000001','ed120000-0000-0000-0000-000000000002'),
 ('ed120000-0000-0000-0000-000000000002','ed120000-0000-0000-0000-000000000001'),
 ('ed120000-0000-0000-0000-000000000001','ed120000-0000-0000-0000-000000000003'),
 ('ed120000-0000-0000-0000-000000000003','ed120000-0000-0000-0000-000000000001');
set local role authenticated;
set local request.jwt.claim.sub='ed120000-0000-0000-0000-000000000001';
do $test$
declare
 source_id uuid:='ed120000-0000-0000-0000-000000000011';
 payload jsonb:=jsonb_build_object('participationMode','physical','workout',
 jsonb_build_object('id',source_id,'plannedGroupLobbyID',source_id,'title','Group test','kind','strength',
 'scheduledStart',now()+interval '1 day','gearIDs',jsonb_build_array('private'),'spotifyPlaylist','private'));
 guests jsonb:='[{"id":"ed120000-0000-0000-0000-000000000002","name":"Guest A"},{"id":"ed120000-0000-0000-0000-000000000003","name":"Guest B"}]';
begin
 if public.create_planned_group_workout_lobby(source_id,payload,'Owner',null,guests)<>source_id then raise exception 'Wrong group ID'; end if;
 if public.create_planned_group_workout_lobby(source_id,payload,'Owner',null,guests)<>source_id then raise exception 'Retry changed ID'; end if;
 if (select count(*) from public.social_workout_participants where session_id=source_id)<>3 then raise exception 'Missing or duplicate participants'; end if;
 if exists(select 1 from public.social_workout_sessions where id=source_id and ((invite_payload->'workout')?'gearIDs' or (invite_payload->'workout')?'spotifyPlaylist' or coordinated_start_at is not null)) then raise exception 'Privacy or start gate failure'; end if;
 begin
 perform public.create_planned_group_workout_lobby(source_id,payload,'Owner',null,
 '[{"id":"ed120000-0000-0000-0000-000000000002"},{"id":"ed120000-0000-0000-0000-000000000004"}]');
 raise exception 'Non-friend invited';
 exception when insufficient_privilege then null; end;
end $test$;
set local request.jwt.claim.sub='ed120000-0000-0000-0000-000000000002';
update public.social_workout_participants set state='accepted' where session_id='ed120000-0000-0000-0000-000000000011' and user_id=auth.uid();
do $test$ begin
 if (select count(*) from public.social_workout_participants where session_id='ed120000-0000-0000-0000-000000000011' and state='accepted')<>1 then raise exception 'Individual acceptance failed'; end if;
end $test$;
set local request.jwt.claim.sub='ed120000-0000-0000-0000-000000000004';
do $test$ begin
 if exists(select 1 from public.social_workout_sessions where id='ed120000-0000-0000-0000-000000000011') or
 exists(select 1 from public.social_workout_participants where session_id='ed120000-0000-0000-0000-000000000011') then raise exception 'Outsider saw group'; end if;
end $test$;
reset role;
select 'planned group lobby tests passed' as result;
rollback;
