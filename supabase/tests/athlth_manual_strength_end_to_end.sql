-- Full manual strength competition regressions. Synthetic identities only;
-- the transaction is rolled back. No external workout or real athlete data.
begin;
do $test$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); d uuid:=gen_random_uuid();
 ex uuid; hold_ex uuid:=gen_random_uuid(); run_ex uuid; nm text; rule jsonb; hold_rule jsonb; setup jsonb; t uuid;
 candidate uuid; hold_candidate uuid; run_candidate uuid; n numeric; who uuid; slot uuid; home uuid; away uuid;
 fmt text; invitees uuid[]; candidate_count integer;
begin
 insert into auth.users(id) values(a),(b),(c),(d);
 insert into public.profiles(id) values(a),(b),(c),(d) on conflict(id) do nothing;
 foreach who in array array[b,c,d] loop
   insert into public.profile_follows(follower_id,following_id) values(a,who),(who,a) on conflict do nothing;
 end loop;
 select id,name into ex,nm from public.exercise_catalog where is_published and category='strength' and not competition_hold_only order by id limit 1;
 select id into run_ex from public.athlth_tournament_activity_templates where is_active and activity_type='running' and metric='distance' and target_value>0 order by id limit 1;
 if ex is null or run_ex is null then raise exception 'Missing regression catalog exercises'; end if;
 insert into public.exercise_catalog(id,slug,name,category,is_published,source_label,competition_hold_only)
 values(hold_ex,'test-'||hold_ex::text,'Plank regression fixture','strength',true,'Regression fixture',true);
 rule:=jsonb_build_object('id',gen_random_uuid(),'activity','strength','measure','repsAtWeight','libraryID',ex,'libraryName',nm,'attempts',2,'pointsWeight',3,'repetitions',10,'kilograms',60,'durationSeconds',60);
 hold_rule:=jsonb_build_object('id',gen_random_uuid(),'activity','strength','measure','holdTime','libraryID',hold_ex,'libraryName','Plank regression fixture','attempts',1,'pointsWeight',1,'repetitions',10,'kilograms',60,'durationSeconds',60,'loadMode','bodyweight');
 setup:=jsonb_build_object('singleEventMode',true,'unlock','all_at_start','selectedExerciseIDs',jsonb_build_array(ex,hold_ex,run_ex),'raceRules',jsonb_build_object('duelMode',true,'exerciseScoringVersion',2,'discipline','workout','scoringMode','winner','reviewHours',48,'exerciseWeights',jsonb_build_object(ex::text,3,hold_ex::text,1),'measureDrafts',jsonb_build_array(rule,hold_rule)));
 if not private.athlth_manual_strength_publication_valid(setup) then raise exception 'Shared publication contract'; end if;
 if private.athlth_manual_strength_publication_valid(jsonb_set(setup,'{raceRules,measureDrafts,1,measure}','"mostReps"')) then raise exception 'Static hold was accepted as repetitions'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 t:=public.athlth_tournament_create_competition('Manual regression mixed duel','league',null,null,4,2,array[b],array[]::text[],'owner',3,null,null,false,array['strength','running'],'owner',7,48,'all',array[]::integer[],'opponent',false,false,3,1,setup);
 select id into candidate from public.athlth_tournament_exercise_candidates where tournament_id=t and exercise_id=ex;
 select id into hold_candidate from public.athlth_tournament_exercise_candidates where tournament_id=t and exercise_id=hold_ex;
 select id into run_candidate from public.athlth_tournament_exercise_candidates where tournament_id=t and activity_template_id=run_ex;
 if candidate is null or hold_candidate is null or run_candidate is null then raise exception 'Candidate missing'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.athlth_tournament_respond(t,true);
 foreach who in array array[a,b] loop
   perform set_config('request.jwt.claim.sub',who::text,true);
   perform public.athlth_tournament_acknowledge_rules(t);
   perform public.athlth_tournament_set_ready(t,true);
 end loop;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.athlth_tournament_start(t);
 update private.athlth_shared_event_slots set opens_at=clock_timestamp()-interval '30 minutes',deadline_at=clock_timestamp()+interval '1 hour' where tournament_id=t;
 begin
   perform public.athlth_shared_event_submit(t,candidate,20,'Raw score bypass',null);
   raise exception 'RAW SCORE BYPASS';
 exception when raise_exception then if sqlerrm='RAW SCORE BYPASS' then raise; end if; end;
 begin
   perform public.athlth_shared_event_submit_manual_strength(t,candidate,'[{"repetitions":20,"kilograms":40}]','');
   raise exception 'WRONG LOAD ACCEPTED';
 exception when raise_exception then if sqlerrm='WRONG LOAD ACCEPTED' then raise; end if; end;
 if public.athlth_competition_submit_local_measurement(t,a,candidate,gen_random_uuid(),99,clock_timestamp()-interval '20 minutes',clock_timestamp()-interval '1 minute') then raise exception 'Strength auto-submission accepted'; end if;
 perform public.athlth_shared_event_submit_manual_strength(t,candidate,'[{"repetitions":12,"kilograms":60},{"repetitions":14,"kilograms":60}]','');
 perform public.athlth_shared_event_submit_manual_strength(t,hold_candidate,'[{"kilograms":0,"seconds":45}]','');
 if not public.athlth_competition_submit_local_measurement(t,a,run_candidate,gen_random_uuid(),600,clock_timestamp()-interval '11 minutes',clock_timestamp()-interval '1 minute') then raise exception 'Running auto-submission failed'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 if exists(select 1 from public.athlth_shared_event_state(t) x where x.user_id=a and (x.score is not null or x.evidence_note is not null)) then raise exception 'Premature mixed result reveal'; end if;
 perform public.athlth_shared_event_submit_manual_strength(t,candidate,'[{"repetitions":13,"kilograms":60}]','');
 if (select x.score from public.athlth_shared_event_state(t) x where x.user_id=a and x.candidate_id=candidate) is distinct from 14 then raise exception 'Strength result not revealed after both submitted'; end if;
 if exists(select 1 from public.athlth_shared_event_state(t) x where x.user_id=a and x.candidate_id in (hold_candidate,run_candidate) and x.score is not null) then raise exception 'Other exercises prematurely revealed'; end if;
 perform public.athlth_shared_event_submit_manual_strength(t,hold_candidate,'[{"kilograms":0,"seconds":40}]','');
 if not public.athlth_competition_submit_local_measurement(t,b,run_candidate,gen_random_uuid(),650,clock_timestamp()-interval '12 minutes',clock_timestamp()-interval '1 minute') then raise exception 'Opponent running auto-submission failed'; end if;
 if (select x.score from public.athlth_shared_event_state(t) x where x.user_id=a and x.candidate_id=run_candidate) is distinct from 600 then raise exception 'Running result not revealed'; end if;
 foreach slot in array array[candidate,hold_candidate,run_candidate] loop
   perform public.athlth_shared_event_review(t,slot,a,true);
 end loop;
 perform set_config('request.jwt.claim.sub',a::text,true);
 foreach slot in array array[candidate,hold_candidate,run_candidate] loop
   perform public.athlth_shared_event_review(t,slot,b,true);
 end loop;
 select reported_score into n from public.athlth_tournament_single_event_results where tournament_id=t and user_id=a;
 if n is distinct from 5 then raise exception 'Wrong final mixed duel points %',n; end if;
 if (select status from public.athlth_tournaments where id=t)<>'completed' then raise exception 'Competition did not finish'; end if;

 -- Existing fixture scorer uses the same canonical strength contract.
 rule:=rule||'{"measure":"fastestReps","loadMode":"shared"}'::jsonb;
 setup:=jsonb_build_object('singleEventMode',false,'selectedExerciseIDs',jsonb_build_array(ex),'raceRules',jsonb_build_object('discipline','workout','scoringMode','winner','reviewHours',48,'exerciseWeights',jsonb_build_object(ex::text,3),'measureDrafts',jsonb_build_array(rule)));
 foreach fmt in array array['league','cup'] loop
 invitees:=case when fmt='league' then array[b] else array[b,c,d] end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 t:=public.athlth_tournament_create_competition('Manual regression '||fmt,fmt,null,null,4,2,invitees,array[]::text[],'owner',1,null,null,false,array['strength'],'owner',7,48,'all',array[]::integer[],'opponent',false,false,3,1,setup);
 foreach who in array invitees loop
   perform set_config('request.jwt.claim.sub',who::text,true);
   perform public.athlth_tournament_respond(t,true);
 end loop;
 foreach who in array array_prepend(a,invitees) loop
   perform set_config('request.jwt.claim.sub',who::text,true);
   perform public.athlth_tournament_acknowledge_rules(t);
   perform public.athlth_tournament_set_ready(t,true);
 end loop;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.athlth_tournament_start(t);
 select s.id,m.home_id,m.away_id into slot,home,away
 from public.athlth_tournament_match_exercises s join public.athlth_tournament_matches m on m.id=s.match_id
 where s.tournament_id=t and m.away_id is not null and s.state='pending' order by s.scheduled_at limit 1;
 if slot is null then raise exception 'No fixture slot %',fmt; end if;
 update public.athlth_tournament_match_exercises set scheduled_at=clock_timestamp()-interval '1 minute',deadline_at=clock_timestamp()+interval '1 hour' where id=slot;
 perform set_config('request.jwt.claim.sub',home::text,true);
 begin
    perform public.athlth_tournament_submit_measured_exercise(slot,1,'Raw score bypass');
    raise exception 'RAW SCORE BYPASS';
 exception when raise_exception then if sqlerrm='RAW SCORE BYPASS' then raise; end if; end;
 perform public.athlth_tournament_submit_manual_strength(slot,'[{"repetitions":10,"kilograms":60,"seconds":21},{"repetitions":10,"kilograms":60,"seconds":30}]','');
 perform set_config('request.jwt.claim.sub',away::text,true);
 if private.athlth_strength_slot_result_released(slot) then raise exception 'Early fixture reveal'; end if;
 perform public.athlth_tournament_submit_manual_strength(slot,'[{"repetitions":10,"kilograms":60,"seconds":25}]','');
 if not private.athlth_strength_slot_result_released(slot) then raise exception 'Fixture result not released'; end if;
 perform public.athlth_tournament_review_exercise(slot,home,true);
 perform set_config('request.jwt.claim.sub',home::text,true);
 perform public.athlth_tournament_review_exercise(slot,away,true);
 perform private.athlth_process_measured_matches();
 if (select home_points from public.athlth_tournament_match_exercises where id=slot) is distinct from 3::numeric then raise exception 'Incorrect fixture points %',fmt; end if;
 if (select away_points from public.athlth_tournament_match_exercises where id=slot) is distinct from 0::numeric then raise exception 'Incorrect loser points %',fmt; end if;
 end loop;
 if has_function_privilege('anon','public.athlth_tournament_submit_manual_strength(uuid,jsonb,text)','EXECUTE') then raise exception 'Anonymous manual reporting'; end if;
end;$test$;
rollback;
