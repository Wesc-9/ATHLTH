-- Train Together "hver for seg": either athlete may start first, and the second
-- one can still record in the same room after the first has finished.
-- All fixtures and state changes are rolled back.
begin;
insert into auth.users(id) values ('29120000-0000-0000-0000-000000000001'),('29120000-0000-0000-0000-000000000002'),('29120000-0000-0000-0000-000000000003');
insert into public.profiles(id) values ('29120000-0000-0000-0000-000000000001'),('29120000-0000-0000-0000-000000000002'),('29120000-0000-0000-0000-000000000003') on conflict(id) do nothing;
insert into public.profile_follows(follower_id,following_id) values ('29120000-0000-0000-0000-000000000001','29120000-0000-0000-0000-000000000002'),('29120000-0000-0000-0000-000000000002','29120000-0000-0000-0000-000000000001')
on conflict do nothing;
insert into public.social_workout_draft_lobbies(source_workout_id,owner_id,partner_id,edit_mode,participation_mode,workout_snapshot) values
('29120000-0000-0000-0000-000000000011','29120000-0000-0000-0000-000000000001','29120000-0000-0000-0000-000000000002','collaborative','remote','{"id":"29120000-0000-0000-0000-000000000011","kind":"running","title":"Apart"}'),
('29120000-0000-0000-0000-000000000012','29120000-0000-0000-0000-000000000001','29120000-0000-0000-0000-000000000002','collaborative','physical','{"id":"29120000-0000-0000-0000-000000000012","kind":"running","title":"Together"}');

set local role authenticated;
set local request.jwt.claim.sub='29120000-0000-0000-0000-000000000001';
select public.approve_social_workout_draft('29120000-0000-0000-0000-000000000011',1);
select public.approve_social_workout_draft('29120000-0000-0000-0000-000000000012',1);
set local request.jwt.claim.sub='29120000-0000-0000-0000-000000000002';
select public.approve_social_workout_draft('29120000-0000-0000-0000-000000000011',1);
select public.approve_social_workout_draft('29120000-0000-0000-0000-000000000012',1);

-- The invited athlete cannot open a room before accepting the invitation.
do $$ declare opened boolean := false; begin
 begin
  perform public.start_remote_shared_workout('29120000-0000-0000-0000-000000000011','{"workout":{"id":"29120000-0000-0000-0000-000000000011"},"participationMode":"remote"}');
  opened := true;
 exception when insufficient_privilege then null;
 end;
 if opened then raise exception 'Unaccepted guest opened the room'; end if;
end $$;

reset role;
set local session_replication_role=replica;
insert into public.direct_conversations(id,user_a,user_b,request_status,requested_by)
values ('29120000-0000-0000-0000-000000000100','29120000-0000-0000-0000-000000000001','29120000-0000-0000-0000-000000000002','accepted','29120000-0000-0000-0000-000000000001');
insert into public.direct_messages(conversation_id,sender_id,recipient_id,attachment_kind,attachment_title,attachment_payload,share_version,source_object_id,source_owner_id)
values ('29120000-0000-0000-0000-000000000100','29120000-0000-0000-0000-000000000002','29120000-0000-0000-0000-000000000001','workout','Apart','{"decision":"accepted"}',3,'29120000-0000-0000-0000-000000000011','29120000-0000-0000-0000-000000000001'),
       ('29120000-0000-0000-0000-000000000100','29120000-0000-0000-0000-000000000002','29120000-0000-0000-0000-000000000001','workout','Together','{"decision":"accepted"}',3,'29120000-0000-0000-0000-000000000012','29120000-0000-0000-0000-000000000001');
set local session_replication_role=origin;
set local role authenticated;

set local request.jwt.claim.sub='29120000-0000-0000-0000-000000000003';
do $$ declare opened boolean := false; begin
 begin
  perform public.start_remote_shared_workout('29120000-0000-0000-0000-000000000011','{"workout":{"id":"29120000-0000-0000-0000-000000000011"},"participationMode":"remote"}');
  opened := true;
 exception when insufficient_privilege then null;
 end;
 if opened then raise exception 'Outsider opened the room'; end if;
end $$;

-- A workout planned in the same place keeps the organizer's countdown.
set local request.jwt.claim.sub='29120000-0000-0000-0000-000000000002';
do $$ declare opened boolean := false; begin
 begin
  perform public.start_remote_shared_workout('29120000-0000-0000-0000-000000000012','{"workout":{"id":"29120000-0000-0000-0000-000000000012"},"participationMode":"physical"}');
  opened := true;
 exception when insufficient_privilege then null;
 end;
 if opened then raise exception 'Same-place workout skipped the organizer'; end if;
end $$;

-- The invited athlete goes first and records.
do $$ declare sid uuid; started timestamptz; begin
 sid := public.start_remote_shared_workout('29120000-0000-0000-0000-000000000011','{"workout":{"id":"29120000-0000-0000-0000-000000000011"},"participationMode":"remote"}');
 select coordinated_start_at into started from public.social_workout_sessions
  where id=sid and creator_id='29120000-0000-0000-0000-000000000001' and status='active';
 if started is null then raise exception 'Room is not open for the organizer''s workout'; end if;
 if (select count(*) from public.social_workout_participants where session_id=sid
      and ((user_id='29120000-0000-0000-0000-000000000001' and state='creator') or (user_id='29120000-0000-0000-0000-000000000002' and state='accepted'))) <> 2
 then raise exception 'Wrong participants'; end if;
 if public.start_remote_shared_workout('29120000-0000-0000-0000-000000000011','{"workout":{"id":"29120000-0000-0000-0000-000000000011"},"participationMode":"remote"}') <> sid
 then raise exception 'Second room opened'; end if;
 update public.social_workout_participants set ready_at=now(),capture_device='iphone'
  where session_id=sid and user_id=auth.uid();
 update public.social_workout_participants set workout_started_at=now()
  where session_id=sid and user_id=auth.uid();
 perform public.finish_social_workout_with_result(sid,started,started+interval '1 second',1,10,null);
end $$;

-- A marker set by hand never lets an outsider add participants.
set local request.jwt.claim.sub='29120000-0000-0000-0000-000000000003';
do $$ declare added boolean := false; sid uuid; begin
 reset role;
 select id into strict sid from public.social_workout_sessions
  where lower(invite_payload #>> '{workout,id}')='29120000-0000-0000-0000-000000000011';
 set local role authenticated;
 perform set_config('athlth.shared_start_session', sid::text, true);
 begin
  insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot)
  values (sid,'29120000-0000-0000-0000-000000000003','29120000-0000-0000-0000-000000000001','accepted','Outsider');
  added := true;
 exception when others then null;
 end;
 perform set_config('athlth.shared_start_session', '', true);
 if added then raise exception 'Outsider joined with a forged marker'; end if;
end $$;

-- The organizer is told, and can still record after the guest has finished.
set local request.jwt.claim.sub='29120000-0000-0000-0000-000000000001';
do $$ declare sid uuid; started timestamptz; begin
 if not exists(select 1 from public.social_inbox_events where recipient_id='29120000-0000-0000-0000-000000000001'
      and entity_type='shared_workout_room' and entity_id='29120000-0000-0000-0000-000000000011')
 then raise exception 'Organizer was not told the room is open'; end if;
 select id,coordinated_start_at into strict sid,started from public.social_workout_sessions
  where lower(invite_payload #>> '{workout,id}')='29120000-0000-0000-0000-000000000011';
 if (select status from public.social_workout_sessions where id=sid) <> 'completed'
 then raise exception 'Fixture should be completed after the only recording'; end if;
 if public.start_remote_shared_workout('29120000-0000-0000-0000-000000000011','{"workout":{"id":"29120000-0000-0000-0000-000000000011"},"participationMode":"remote"}') <> sid
 then raise exception 'Organizer got a different room'; end if;
 if (select status from public.social_workout_sessions where id=sid) <> 'active'
 then raise exception 'Room was not reopened'; end if;
 update public.social_workout_participants set ready_at=now(),capture_device='iphone'
  where session_id=sid and user_id=auth.uid();
 update public.social_workout_participants set workout_started_at=now()
  where session_id=sid and user_id=auth.uid();
 perform public.finish_social_workout_with_result(sid,started,started+interval '1 second',1,12,null);
 if (select count(*) from public.social_workout_final_results where session_id=sid) <> 2
 then raise exception 'Both results should be in the same room'; end if;
 declare again boolean := false; begin
  begin
   perform public.start_remote_shared_workout('29120000-0000-0000-0000-000000000011','{"workout":{"id":"29120000-0000-0000-0000-000000000011"},"participationMode":"remote"}');
   again := true;
  exception when unique_violation then null;
  end;
  if again then raise exception 'A recorded athlete restarted the room'; end if;
 end;
end $$;
reset role;
rollback;
select 'Either athlete can start a remote shared workout first' as result;
