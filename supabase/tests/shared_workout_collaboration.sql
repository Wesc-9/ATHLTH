-- Disposable fixtures only: seed a started room, then restore all triggers
-- before testing permissions as actual authenticated participants.
begin;
insert into auth.users(id) values ('31710000-0000-0000-0000-000000000001'),
 ('31710000-0000-0000-0000-000000000002'),('31710000-0000-0000-0000-000000000003');
insert into public.profiles(id) values ('31710000-0000-0000-0000-000000000001'),
 ('31710000-0000-0000-0000-000000000002'),('31710000-0000-0000-0000-000000000003') on conflict(id) do nothing;
set local session_replication_role=replica;
insert into public.social_workout_sessions(id,creator_id,title,workout_kind,status,started_at,coordinated_start_at,workout_phase)
values('31710000-0000-0000-0000-000000000011','31710000-0000-0000-0000-000000000001',
 'Shared strength','strength','active',now()-interval '2 minutes',now()-interval '2 minutes','active');
insert into public.social_workout_participants(id,session_id,user_id,invited_by,state,display_name_snapshot,invited_at,ready_at,capture_device,workout_started_at)
values
 ('31710000-0000-0000-0000-000000000021','31710000-0000-0000-0000-000000000011','31710000-0000-0000-0000-000000000001','31710000-0000-0000-0000-000000000001','creator','Owner',now()-interval '3 minutes',now()-interval '3 minutes','iphone',now()-interval '2 minutes'),
 ('31710000-0000-0000-0000-000000000022','31710000-0000-0000-0000-000000000011','31710000-0000-0000-0000-000000000002','31710000-0000-0000-0000-000000000001','accepted','Partner',now()-interval '3 minutes',now()-interval '3 minutes','iphone',now()-interval '2 minutes');
set local session_replication_role=origin;
set local role authenticated;
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000001';
insert into public.social_workout_live_states(session_id,user_id,display_name_snapshot,workout_kind,payload)
values('31710000-0000-0000-0000-000000000011',auth.uid(),'Owner','strength',
'{"exercises":[{"name":"Squat","exerciseIndex":0,"current":true,"occurrenceID":"31710000-0000-0000-0000-000000000031","localExerciseID":"31710000-0000-0000-0000-000000000032","sets":[{"number":1,"setID":"31710000-0000-0000-0000-000000000033","completed":true,"weightKilograms":115,"reps":10},{"number":2,"setID":"31710000-0000-0000-0000-000000000034","completed":false,"plannedWeightKilograms":115,"plannedReps":10}]}]}');
do $test$ begin
 if exists(select 1 from public.social_workout_live_states where user_id=auth.uid()
 and (payload#>'{exercises,0,sets,0}') ? 'weightKilograms') then raise exception 'Default consent leaked details'; end if;
 if public.shared_workout_details_allowed('31710000-0000-0000-0000-000000000011') then raise exception 'Default opt-in'; end if;
end $test$;
insert into public.shared_workout_detail_consents(source_id,user_id,share_details)
values('31710000-0000-0000-0000-000000000011',auth.uid(),true);
update public.social_workout_live_states set payload=jsonb_set(payload,'{exercises,0,sets,0,weightKilograms}','115')
where user_id=auth.uid();
-- Pulse must remain private even when weights are already shared.
update public.social_workout_live_states set payload=payload||'{"heartRateBPM":142}'::jsonb where user_id=auth.uid();
do $pulse$ begin
 if public.shared_workout_pulse_allowed('31710000-0000-0000-0000-000000000011')
 or exists(select 1 from public.social_workout_live_states where user_id=auth.uid() and payload?'heartRateBPM')
 then raise exception 'Pulse leaked without separate consent'; end if;
end $pulse$;
select public.set_shared_workout_detail_preferences('31710000-0000-0000-0000-000000000011',null,true);
update public.social_workout_live_states set payload=payload||'{"heartRateBPM":142}'::jsonb where user_id=auth.uid();
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000002';
do $test$ begin
 if (select payload#>>'{exercises,0,sets,0,weightKilograms}' from public.social_workout_live_states
 where user_id='31710000-0000-0000-0000-000000000001') is distinct from '115' then raise exception 'Opt-in details unavailable'; end if;
 if (select payload->>'heartRateBPM' from public.social_workout_live_states
 where user_id='31710000-0000-0000-0000-000000000001') is distinct from '142'
 then raise exception 'Opt-in pulse unavailable'; end if;
 if exists(select 1 from public.shared_workout_detail_consents) then raise exception 'Read another consent'; end if;
end $test$;
insert into public.social_workout_live_states(session_id,user_id,display_name_snapshot,workout_kind,payload)
values('31710000-0000-0000-0000-000000000011',auth.uid(),'Partner','strength',
'{"exercises":[{"name":"Squat","exerciseIndex":3,"current":true,"occurrenceID":"31710000-0000-0000-0000-000000000031","sets":[{"number":1,"completed":false}]}]}');
insert into public.workout_social_reactions(scope,context_id,target_kind,target_id,target_user_id,actor_id,emoji)
values('shared','31710000-0000-0000-0000-000000000011','set','31710000-0000-0000-0000-000000000033',
 '31710000-0000-0000-0000-000000000001',auth.uid(),'👍');
do $test$ begin
 begin
 insert into public.workout_social_reactions(scope,context_id,target_kind,target_id,target_user_id,actor_id,emoji)
 values('shared','31710000-0000-0000-0000-000000000011','set','31710000-0000-0000-0000-000000000034',
 '31710000-0000-0000-0000-000000000001',auth.uid(),'🔥');
 raise exception 'TEST FAILED: reacted to unfinished set';
 exception when raise_exception then if SQLERRM like 'TEST FAILED:%' then raise; end if; end;
end $test$;
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000001';
select public.set_shared_workout_detail_preferences('31710000-0000-0000-0000-000000000011',null,false);
do $pulse$ begin
 if not public.shared_workout_details_allowed('31710000-0000-0000-0000-000000000011')
 or exists(select 1 from public.social_workout_live_states where user_id=auth.uid() and payload?'heartRateBPM')
 then raise exception 'Pulse revocation did not preserve detail consent or scrub pulse'; end if;
end $pulse$;
update public.shared_workout_detail_consents set share_details=false where user_id=auth.uid();
insert into public.shared_workout_actions(id,source_id,session_id,sender_id,recipient_id,kind,payload)
values('31710000-0000-0000-0000-000000000041','31710000-0000-0000-0000-000000000011','31710000-0000-0000-0000-000000000011',
 auth.uid(),'31710000-0000-0000-0000-000000000002','sync','{"title":"Sync","order":["31710000-0000-0000-0000-000000000031"]}');
do $test$ begin
 begin
 update public.shared_workout_actions set status='accepted' where id='31710000-0000-0000-0000-000000000041';
 raise exception 'TEST FAILED: sender approved own request';
 exception when insufficient_privilege then null; end;
end $test$;
insert into public.shared_workout_actions(id,source_id,session_id,sender_id,recipient_id,kind,payload)
values('31710000-0000-0000-0000-000000000042','31710000-0000-0000-0000-000000000011','31710000-0000-0000-0000-000000000011',
 auth.uid(),'31710000-0000-0000-0000-000000000002','competition','{"title":"Squat challenge","metric":"reps"}');
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000002';
do $test$ begin
 if exists(select 1 from public.social_workout_live_states where user_id='31710000-0000-0000-0000-000000000001'
 and (payload#>'{exercises,0,sets,0}') ? 'weightKilograms') then raise exception 'Consent revocation left stored details'; end if;
end $test$;
update public.shared_workout_actions set status='accepted' where id in
 ('31710000-0000-0000-0000-000000000041','31710000-0000-0000-0000-000000000042');
insert into public.shared_workout_mini_scores(action_id,user_id,value)
values('31710000-0000-0000-0000-000000000042',auth.uid(),12);
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000001';
do $test$ begin
 if exists(select 1 from public.shared_workout_mini_scores) then raise exception 'Opponent score revealed early'; end if;
end $test$;
update public.shared_workout_actions set status='cancelled' where id='31710000-0000-0000-0000-000000000041';
insert into public.shared_workout_mini_scores(action_id,user_id,value)
values('31710000-0000-0000-0000-000000000042',auth.uid(),10);
do $test$ begin
 if (select count(*) from public.shared_workout_mini_scores)<>2 then raise exception 'Results did not reveal after both submissions'; end if;
 if not exists(select 1 from public.workout_social_reactions where target_user_id=auth.uid()) then raise exception 'Received reaction missing'; end if;
end $test$;
insert into public.shared_workout_actions(id,source_id,session_id,sender_id,recipient_id,kind,payload)
values('31710000-0000-0000-0000-000000000051','31710000-0000-0000-0000-000000000011','31710000-0000-0000-0000-000000000011',
 auth.uid(),'31710000-0000-0000-0000-000000000002','clock','{"title":"Round","duration":60}');
do $clock$ begin
 begin
 update public.shared_workout_actions set status='accepted' where id='31710000-0000-0000-0000-000000000051';
 raise exception 'TEST FAILED: sender accepted own clock';
 exception when insufficient_privilege then null; end;
end $clock$;
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000002';
update public.shared_workout_actions set status='accepted' where id='31710000-0000-0000-0000-000000000051';
do $clock$ begin
 if not exists(select 1 from public.shared_workout_actions
 where id='31710000-0000-0000-0000-000000000051' and responded_at is not null and status='accepted')
 then raise exception 'Clock has no authoritative timestamp'; end if;
end $clock$;
update public.shared_workout_actions set status='cancelled' where id='31710000-0000-0000-0000-000000000051';
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000001';
insert into public.social_workout_messages(session_id,sender_id,sender_display_name,body)
values('31710000-0000-0000-0000-000000000011',auth.uid(),'Owner','Test message');
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000002';
do $test$ begin
 if not exists(select 1 from public.social_workout_messages where body='Test message')
 then raise exception 'Accepted partner cannot read workout message'; end if;
end $test$;
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000003';
do $test$ begin
 if exists(select 1 from public.social_workout_messages) then raise exception 'Private workout chat leaked'; end if;
 begin
 insert into public.social_workout_live_states(session_id,user_id,display_name_snapshot,workout_kind,payload)
 values('31710000-0000-0000-0000-000000000011',auth.uid(),'Outsider','strength','{}');
 raise exception 'TEST FAILED: outsider published progress';
 exception when insufficient_privilege then null; end;
 begin
 insert into public.social_workout_messages(session_id,sender_id,sender_display_name,body)
 values('31710000-0000-0000-0000-000000000011',auth.uid(),'Outsider','Unauthorized');
 raise exception 'TEST FAILED: outsider sent message';
 exception when insufficient_privilege then null; end;
 if exists(select 1 from public.shared_workout_actions) or exists(select 1 from public.shared_workout_mini_scores)
 or exists(select 1 from public.workout_social_reactions) or exists(select 1 from public.social_workout_live_states)
 then raise exception 'Private collaboration leaked to outsider'; end if;
end $test$;
-- The summary: hidden weights stay hidden after the workout, and the athlete
-- can still choose to show them there.
reset role;
set local session_replication_role=replica;
update public.social_workout_participants set workout_finished_at=now() where session_id='31710000-0000-0000-0000-000000000011';
update public.social_workout_sessions set status='completed',workout_phase='completed',ended_at=now() where id='31710000-0000-0000-0000-000000000011';
set local session_replication_role=origin;
set local role authenticated;
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000001';
select public.set_shared_workout_detail_preferences('31710000-0000-0000-0000-000000000011',false,null);
update public.social_workout_live_states set payload=jsonb_set(payload,'{exercises,0,sets,0,weightKilograms}','115') where user_id=auth.uid();
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000002';
do $summary$ begin
 if exists(select 1 from public.social_workout_live_states where user_id='31710000-0000-0000-0000-000000000001'
 and (payload#>'{exercises,0,sets,0}') ? 'weightKilograms') then raise exception 'Hidden weight leaked in the summary'; end if;
end $summary$;
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000001';
select public.set_shared_workout_detail_preferences('31710000-0000-0000-0000-000000000011',true,null);
update public.social_workout_live_states set payload=jsonb_set(payload,'{exercises,0,sets,0,weightKilograms}','115') where user_id=auth.uid();
set local request.jwt.claim.sub='31710000-0000-0000-0000-000000000002';
do $summary$ begin
 if (select payload#>>'{exercises,0,sets,0,weightKilograms}' from public.social_workout_live_states
 where user_id='31710000-0000-0000-0000-000000000001') is distinct from '115' then raise exception 'Weight not shown after opting in from the summary'; end if;
end $summary$;
reset role;
rollback;
select 'Shared workout collaboration regressions passed' as result;
