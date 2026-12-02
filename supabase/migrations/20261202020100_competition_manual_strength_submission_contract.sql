-- Staged manual strength submission, server-derived scores and metric direction.
-- Publishing stays locked; no automatic strength evidence or raw-score bypass.
create or replace function private.athlth_shared_manual_strength_rule(p_tournament uuid,p_candidate uuid)
returns jsonb language sql stable set search_path='' as $$
 select case when count(*)=1 then (jsonb_agg(r.value)->0) end
 from public.athlth_tournaments t
 join public.athlth_tournament_exercise_candidates c on c.tournament_id=t.id and c.id=p_candidate
 cross join lateral jsonb_array_elements(case when jsonb_typeof(t.race_rules->'measureDrafts')='array'
      then t.race_rules->'measureDrafts' else '[]'::jsonb end) r
 where t.id=p_tournament and c.selected_position is not null and c.exercise_id is not null
   and r.value->>'activity'='strength'
   and lower(r.value->>'libraryID')=c.exercise_id::text;
$$;
revoke all on function private.athlth_shared_manual_strength_rule(uuid,uuid) from public,anon,authenticated;

create or replace function private.athlth_manual_strength_metric(p_measure text)
returns text language sql immutable set search_path='' as $$
 select case
   when p_measure in ('mostReps','repsAtWeight','repsInTime') then 'repetitions'
   when p_measure in ('heaviest','heaviestForReps') then 'kilograms'
   when p_measure='volume' then 'volume'
   when p_measure='relativeStrength' then 'ratio'
   when p_measure='holdTime' then 'time'
   when p_measure='fastestReps' then 'fastest_time'
 end;
$$;
revoke all on function private.athlth_manual_strength_metric(text) from public,anon,authenticated;;

CREATE OR REPLACE FUNCTION private.athlth_single_event_exercise_definitions(p_tournament uuid)
 RETURNS TABLE(candidate_id uuid, title text, metric text, target_value numeric, activity text, sort_order integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select c.id,coalesce(a.title,e.name),coalesce(private.athlth_manual_strength_metric(rule.value->>'measure'),a.metric,'repetitions'),a.target_value,
        coalesce(a.activity_type,'strength'),c.selected_position::integer
 from public.athlth_tournament_exercise_candidates c
 left join public.athlth_tournament_activity_templates a on a.id=c.activity_template_id
 left join public.exercise_catalog e on e.id=c.exercise_id
 left join lateral (select private.athlth_shared_manual_strength_rule(c.tournament_id,c.id) value) rule on true
 where c.tournament_id=p_tournament and c.selected_position is not null
   and (a.id is not null or e.id is not null)
 order by c.selected_position,c.id;
$function$;

CREATE OR REPLACE FUNCTION private.athlth_shared_event_submit_impl(p_tournament uuid, p_candidate uuid, p_score numeric, p_evidence text, p_source_workout uuid, p_attempts jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; s private.athlth_shared_event_slots%rowtype; d record; a record; actor uuid:=auth.uid(); actual numeric; locked_rule jsonb;
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' or not t.single_event_mode or t.race_rules->>'exerciseScoringVersion' is distinct from '2'
    or not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=t.id and e.user_id=actor
       and e.response='accepted' and e.removed_at is null and e.is_ready and e.agreed_rule_version=t.rule_version)
 then raise exception 'Not an eligible participant'; end if;
 select * into s from private.athlth_shared_event_slots where tournament_id=t.id and candidate_id=p_candidate;
 if not found or s.opens_at is null or clock_timestamp()<s.opens_at or clock_timestamp()>=s.deadline_at or s.closed_at is not null
    or nullif(t.race_rules->>'competitionEndsAt','')::timestamptz<=clock_timestamp()
 then raise exception 'Exercise is not open'; end if;
 select * into d from private.athlth_single_event_exercise_definitions(t.id) where candidate_id=p_candidate;
 if not found or d.metric not in ('distance','duration','repetitions','time','kilograms','volume','ratio','fastest_time') then raise exception 'Invalid exercise'; end if;
 locked_rule:=private.athlth_shared_manual_strength_rule(t.id,p_candidate);
 if locked_rule is not null then
    if d.activity<>'strength' or p_attempts is null or p_source_workout is not null or p_score is not null
       then raise exception 'Report manual attempts for the agreed strength rule'; end if;
    actual:=private.athlth_manual_strength_best_attempt(locked_rule,p_attempts);
    if actual is null then raise exception 'Attempts do not match the agreed rule'; end if;
 elsif p_attempts is not null then raise exception 'No manual strength rule for this exercise'; end if;
 if t.proof_mode='verified' and p_source_workout is null then raise exception 'A verified workout is required'; end if;
 if p_source_workout is not null then
   -- Whole-activity records can establish distance/time only, not a specific strength set.
   if d.activity not in ('running','walking') or d.metric not in ('distance','duration') or d.target_value is null
      then raise exception 'Automatic source matching is not available for this exercise'; end if;
   select w.* into a from public.social_challenge_attempts w join public.social_challenges c on c.id=w.challenge_id
   where w.user_id=actor and w.source_workout_id=p_source_workout and w.verification='athlth' and w.is_eligible
     and c.sport=d.activity and w.started_at>=s.opens_at and w.ended_at<=least(s.deadline_at,clock_timestamp())
     and w.ended_at>w.started_at order by w.submitted_at desc limit 1;
   if not found then raise exception 'Original workout not eligible'; end if;
   if d.metric='distance' and abs(a.distance_meters-d.target_value)<=d.target_value*0.02 then actual:=a.duration_seconds;
   elsif d.metric='duration' and abs(a.duration_seconds-d.target_value)<=5 then actual:=a.distance_meters;
   else raise exception 'Workout does not match the exercise target'; end if;
 elsif locked_rule is null then actual:=p_score; end if;
 if actual is null or actual not between 0 and 100000000 or (d.metric='distance' and actual<=0)
    or (d.metric='repetitions' and trunc(actual)<>actual)
    or length(btrim(coalesce(p_evidence,''))) not between 3 and 500 then raise exception 'Invalid result'; end if;
 insert into private.athlth_shared_event_scores(tournament_id,candidate_id,user_id,score,evidence_note,source_workout_id,state,submitted_at)
 values(t.id,p_candidate,actor,actual,btrim(p_evidence),p_source_workout,'submitted',clock_timestamp())
 on conflict(tournament_id,candidate_id,user_id) do update set score=excluded.score,evidence_note=excluded.evidence_note,
  source_workout_id=excluded.source_workout_id,state='submitted',submitted_at=excluded.submitted_at
 where private.athlth_shared_event_scores.state='rejected';
 if not found then raise exception 'Already submitted or decided'; end if;
end;$function$;

revoke all on function private.athlth_shared_event_submit_impl(uuid,uuid,numeric,text,uuid,jsonb) from public,anon,authenticated;
create or replace function public.athlth_shared_event_submit(p_tournament uuid,p_candidate uuid,p_score numeric,p_evidence text,p_source_workout uuid default null)
returns void language sql security definer set search_path='' as $$
 select private.athlth_shared_event_submit_impl(p_tournament,p_candidate,p_score,p_evidence,p_source_workout,null);
$$;
revoke all on function public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid) from public,anon;
grant execute on function public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid) to authenticated;
create or replace function public.athlth_shared_event_submit_manual_strength(p_tournament uuid,p_candidate uuid,p_attempts jsonb,p_evidence text)
returns void language sql security definer set search_path='' as $$
 select private.athlth_shared_event_submit_impl(p_tournament,p_candidate,null,
   coalesce(nullif(btrim(p_evidence),''),'Manuelt registrert · tillitsbasert'),null,p_attempts);
$$;
revoke all on function public.athlth_shared_event_submit_manual_strength(uuid,uuid,jsonb,text) from public,anon;
grant execute on function public.athlth_shared_event_submit_manual_strength(uuid,uuid,jsonb,text) to authenticated;;

CREATE OR REPLACE FUNCTION private.athlth_exercise_points(p_rules jsonb, p_metric text, p_exercise uuid, p_scores jsonb, p_athlete_count integer)
 RETURNS TABLE(user_id uuid, points numeric)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 with cfg as (
   select coalesce(p_rules->>'scoringMode','ranking') mode,
      coalesce((p_rules->>'pointsPerExercise')::integer,1) unit,
      coalesce((p_rules->'exerciseWeights'->>p_exercise::text)::integer,1) weight,
      (p_rules->'scoringGoals'->>p_exercise::text)::numeric goal
 ), adjusted as (
   select s.key::uuid athlete,
     round(s.value::numeric * (1 + case when p_metric in ('distance','fastest_time') then -1 else 1 end *
      coalesce((p_rules->'handicapPercentages'->>s.key)::numeric,0)/100),6) value
   from jsonb_each_text(coalesce(p_scores,'{}'::jsonb)) s
 ), ordered as (
   select a.*,c.*,rank() over(order by case when c.mode='closest' then abs(a.value-c.goal)
       when p_metric in ('distance','fastest_time') then a.value else -a.value end) placement
   from adjusted a cross join cfg c
 )
 select athlete, weight*unit*case mode
   when 'completion' then 1
   when 'target' then case when goal is not null and
     (case when p_metric in ('distance','fastest_time') then value<=goal else value>=goal end) then 1 else 0 end
   when 'winner' then case when placement=1 then 1 else 0 end
   when 'closest' then case when goal is not null and placement=1 then 1 else 0 end
   else greatest(0,p_athlete_count-placement+1)
 end::numeric
 from ordered;
$function$;

CREATE OR REPLACE FUNCTION private.athlth_legacy_strength_results_released(p_tournament uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce((
   select case
     when not private.athlth_tournament_is_entrant(t.id) then false
     when t.race_rules->>'exerciseScoringVersion' is distinct from '1' then true
     else not exists(select 1 from public.athlth_tournament_entries participant
       where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
         and not exists(select 1 from public.athlth_tournament_single_event_results finished
           where finished.tournament_id=t.id and finished.user_id=participant.user_id
             and finished.review_status in ('submitted','approved') and finished.exercise_scores is not null))
   end
   from public.athlth_tournaments t where t.id=p_tournament
 ),false);
$function$;

CREATE OR REPLACE FUNCTION private.athlth_shared_event_tick(p_tournament uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; slot record; current_time_at timestamptz:=clock_timestamp(); cap timestamptz; athlete_count integer;
begin
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' or not t.single_event_mode or t.race_rules->>'exerciseScoringVersion' is distinct from '2' then return; end if;
 cap:=nullif(t.race_rules->>'competitionEndsAt','')::timestamptz;
 for slot in select s.* from private.athlth_shared_event_slots s where s.tournament_id=t.id and s.closed_at is null order by s.sort_order loop
   if slot.opens_at is null and (cap<=current_time_at or not exists(
      select 1 from private.athlth_shared_event_slots prior where prior.tournament_id=t.id and prior.sort_order<slot.sort_order and prior.closed_at is null)) then
     slot.opens_at:=current_time_at;
     slot.deadline_at:=least(cap,current_time_at+make_interval(hours=>t.completion_hours));
     update private.athlth_shared_event_slots s set opens_at=slot.opens_at,deadline_at=slot.deadline_at
       where s.tournament_id=t.id and s.candidate_id=slot.candidate_id;
   end if;
   -- Uncontested local evidence may be auto-confirmed only under a new,
   -- explicitly agreed review-timeout rule. It is not sensor verification.
   if t.race_rules ? 'reviewHours' then
     update private.athlth_shared_event_scores r set state='approved',auto_approved=true
     where r.tournament_id=t.id and r.candidate_id=slot.candidate_id and r.state='submitted'
       and r.submitted_at+make_interval(hours=>(t.race_rules->>'reviewHours')::integer)<=current_time_at;
     if found then insert into public.athlth_tournament_audit(tournament_id,event,info)
       values(t.id,'exercise_review_timeout',jsonb_build_object('candidate',slot.candidate_id)); end if;
   end if;
   if slot.deadline_at<=current_time_at or cap<=current_time_at then
     insert into private.athlth_shared_event_scores(tournament_id,candidate_id,user_id,state)
     select t.id,slot.candidate_id,e.user_id,'missed' from public.athlth_tournament_entries e
      where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
     on conflict(tournament_id,candidate_id,user_id) do update set state='missed',score=null,evidence_note=null,source_workout_id=null
        where private.athlth_shared_event_scores.state='rejected';
   end if;
   if not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
       and not exists(select 1 from private.athlth_shared_event_scores r where r.tournament_id=t.id and r.candidate_id=slot.candidate_id and r.user_id=e.user_id and r.state in ('approved','missed'))) then
     update private.athlth_shared_event_slots s set closed_at=current_time_at where s.tournament_id=t.id and s.candidate_id=slot.candidate_id;
   end if;
 end loop;
 if not exists(select 1 from private.athlth_shared_event_slots s where s.tournament_id=t.id and s.closed_at is null)
    and exists(select 1 from private.athlth_shared_event_slots s where s.tournament_id=t.id) then
   select count(*) into athlete_count from public.athlth_tournament_entries e where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null;
   if not exists(select 1 from private.athlth_shared_event_scores r where r.tournament_id=t.id and r.state='approved') then
      update public.athlth_tournaments set status='cancelled',completed_at=current_time_at where id=t.id;
   else
      with per_exercise as (
       select d.candidate_id,d.metric,coalesce(c.activity_template_id,c.exercise_id) exercise_id,
              jsonb_object_agg(r.user_id::text,r.score) scores
       from private.athlth_shared_event_scores r
       join private.athlth_single_event_exercise_definitions(t.id) d on d.candidate_id=r.candidate_id
       join public.athlth_tournament_exercise_candidates c on c.id=d.candidate_id
       join public.athlth_tournament_entries e on e.tournament_id=r.tournament_id and e.user_id=r.user_id
       where r.tournament_id=t.id and r.state='approved' and e.response='accepted' and e.removed_at is null
       group by d.candidate_id,d.metric,c.activity_template_id,c.exercise_id
      ), totals as (
       select pts.user_id,sum(pts.points) as points,
              coalesce(jsonb_object_agg(x.candidate_id::text,x.scores->pts.user_id::text)
                filter (where (select count(*) from jsonb_object_keys(x.scores))=athlete_count),'{}'::jsonb) as scores
       from per_exercise x cross join lateral private.athlth_exercise_points(t.race_rules,x.metric,x.exercise_id,x.scores,athlete_count) pts
       group by pts.user_id
      )
      insert into public.athlth_tournament_single_event_results(tournament_id,user_id,reported_score,evidence_note,exercise_scores,review_status,submitted_at)
      select t.id,e.user_id,coalesce(x.points,0),'Individuelle øvelsesresultater',coalesce(x.scores,'{}'::jsonb),'approved',current_time_at
      from public.athlth_tournament_entries e left join totals x on x.user_id=e.user_id
      where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
      on conflict(tournament_id,user_id) do nothing;
      update public.athlth_tournaments set status='completed',completed_at=current_time_at where id=t.id;
   end if;
   insert into public.athlth_tournament_audit(tournament_id,actor_id,event) values(t.id,t.owner_id,'single_event_exercises_closed');
 end if;
end;$function$;

CREATE OR REPLACE FUNCTION public.athlth_tournament_create_competition(p_title text, p_format text, p_club uuid, p_season uuid, p_group_size integer, p_qualifiers integer, p_invitees uuid[], p_warmup_titles text[], p_exercise_mode text, p_exercise_count integer, p_proposals_close timestamp with time zone, p_votes_close timestamp with time zone, p_approve_player_changes boolean, p_allowed_activities text[], p_rules_authority text, p_cadence_days integer, p_completion_hours integer, p_rotation_mode text, p_rest_weekdays integer[], p_proof_mode text, p_public_results boolean, p_allow_extensions boolean, p_win_points integer, p_draw_points integer, p_setup jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v uuid; v_exercise record; v_count integer:=0; previous public.athlth_tournaments%rowtype; parent_id uuid; previous_number integer; selected_ids jsonb;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 -- Explicit fail-closed gate until creation, registered exercise identity and
 -- end-to-end acceptance tests are ready for custom measurement rules.
 if coalesce(p_setup->'raceRules'->'measureDrafts','[]'::jsonb) <> '[]'::jsonb then
    raise exception 'Custom competition measures are not publishable yet'; end if;
 if p_setup->'raceRules' ? 'scoringMode' then
   if p_setup->'raceRules'->>'scoringMode' not in ('ranking','winner','target','closest','completion')
      or p_setup->'raceRules'->>'discipline' is distinct from 'workout'
      or p_proof_mode<>'opponent'
      or coalesce((p_setup->'raceRules'->>'pointsPerExercise')::integer,1) not between 1 and 10
      or coalesce((p_setup->'raceRules'->>'reviewHours')::integer,48) not between 12 and 168
      then raise exception 'Invalid scoring method or unsupported verification'; end if;
   if jsonb_typeof(coalesce(p_setup->'raceRules'->'handicapPercentages','{}'::jsonb))<>'object'
      or jsonb_typeof(coalesce(p_setup->'raceRules'->'scoringGoals','{}'::jsonb))<>'object'
      or jsonb_typeof(coalesce(p_setup->'raceRules'->'exerciseWeights','{}'::jsonb))<>'object'
      then raise exception 'Invalid scoring configuration'; end if;
   if exists(select 1 from jsonb_each(coalesce(p_setup->'raceRules'->'handicapPercentages','{}')) h
     where h.key::uuid not in (select auth.uid() union select unnest(p_invitees))
       or jsonb_typeof(h.value)<>'number' or (h.value #>> '{}')::numeric not between 0 and 30
       or (h.value #>> '{}')::numeric<>trunc((h.value #>> '{}')::numeric))
   then raise exception 'Handicap must be 0–30 percent for an invited participant'; end if;
   if exists(select 1 from jsonb_each(coalesce(p_setup->'raceRules'->'scoringGoals','{}')) g
     where jsonb_typeof(g.value)<>'number' or (g.value #>> '{}')::numeric not between 0.000001 and 100000000
        or not exists(select 1 from jsonb_array_elements_text(coalesce(p_setup->'selectedExerciseIDs','[]'::jsonb)) x(id) where lower(x.id)=g.key))
   then raise exception 'Invalid exercise goal'; end if;
   if exists(select 1 from jsonb_each(coalesce(p_setup->'raceRules'->'exerciseWeights','{}')) w
     where jsonb_typeof(w.value)<>'number' or (w.value #>> '{}')::numeric not between 1 and 5
        or (w.value #>> '{}')::numeric<>trunc((w.value #>> '{}')::numeric)
        or not exists(select 1 from jsonb_array_elements_text(coalesce(p_setup->'selectedExerciseIDs','[]'::jsonb)) x(id) where lower(x.id)=w.key))
   then raise exception 'Invalid exercise weight'; end if;
   if p_setup->'raceRules'->>'scoringMode' in ('target','closest') and
      (not (p_setup ? 'selectedExerciseIDs') or exists(
         select 1 from jsonb_array_elements_text(p_setup->'selectedExerciseIDs') x(id)
         where not coalesce(p_setup->'raceRules'->'scoringGoals','{}'::jsonb) ? lower(x.id)))
   then raise exception 'Set a goal for each explicitly selected exercise'; end if;
 end if;
 parent_id:=nullif(p_setup->'raceRules'->>'previousCompetitionID','')::uuid;
 if parent_id is not null then
   select * into previous from public.athlth_tournaments where id=parent_id for update;
   if not found or previous.status<>'completed' then raise exception 'Previous competition must be completed'; end if;
   if previous.race_rules->>'duelMode'='true' then
     if auth.uid()=previous.owner_id or p_setup->'raceRules'->>'duelMode' is distinct from 'true'
       or cardinality(coalesce(p_invitees,array[]::uuid[]))<>1 or p_invitees[1] is distinct from previous.owner_id
       or not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=previous.id and e.user_id=auth.uid() and e.response='accepted' and e.removed_at is null)
       or p_setup->'raceRules' ? 'seasonNumber'
       or p_exercise_mode<>'owner' or not (p_setup ? 'selectedExerciseIDs')
     then raise exception 'The previous invited athlete chooses the rematch exercises'; end if;
   else
     previous_number:=coalesce((previous.race_rules->>'seasonNumber')::integer,1);
     if previous.single_event_mode or previous.owner_id<>auth.uid() or p_format<>previous.format
       or p_club is distinct from previous.club_id
       or coalesce((p_setup->>'singleEventMode')::boolean,false)
       or (p_setup->'raceRules'->>'seasonNumber')::integer is distinct from previous_number+1
     then raise exception 'Invalid next season'; end if;
   end if;
   if exists(select 1 from public.athlth_tournaments t where (t.race_rules->>'previousCompetitionID')::uuid=parent_id and t.status<>'cancelled')
   then raise exception 'A continuation already exists'; end if;
 elsif p_setup->'raceRules' ? 'seasonNumber' and
   (coalesce((p_setup->>'singleEventMode')::boolean,false) or (p_setup->'raceRules'->>'seasonNumber')::integer is distinct from 1)
 then raise exception 'First season must be season 1'; end if;
 if nullif(p_setup->'raceRules'->>'competitionEndsAt','') is not null and (
    (p_setup->'raceRules'->>'competitionEndsAt')::timestamptz<=greatest(clock_timestamp(),coalesce((p_setup->>'startsAt')::timestamptz,clock_timestamp()))
    or (p_setup->'raceRules'->>'competitionEndsAt')::timestamptz>clock_timestamp()+interval '366 days')
 then raise exception 'Competition end must be after start and within one year'; end if;
 if p_setup->'raceRules'->>'duelMode'='true' and
    (not coalesce((p_setup->>'singleEventMode')::boolean,false)
     or p_format<>'league' or cardinality(coalesce(p_invitees,array[]::uuid[]))<>1
     or p_invitees[1]=auth.uid() or p_invitees[1] is null
     or p_club is not null or p_season is not null
     or coalesce(p_setup->'raceRules'->>'exerciseScoringVersion','') not in ('1','2')
     or coalesce(p_setup->>'unansweredPolicy','cancel')<>'cancel'
     or coalesce(p_setup->>'invitationPermission','admin')<>'admin'
     or coalesce(p_setup->>'joinApproval','admin')<>'admin'
     or p_public_results) then
   raise exception 'Duel requires exactly two private participants and exercise scoring';
 end if;
 if p_setup->'raceRules'->>'exerciseScoringVersion'='2' and p_proof_mode='verified' then
   raise exception 'Automatic source attestation is not supported for every selected exercise';
 end if;
 if p_setup->'raceRules'->>'exerciseScoringVersion' in ('1','2') and
    (not coalesce((p_setup->>'singleEventMode')::boolean,false)
     or p_setup->'raceRules'->>'discipline' is distinct from 'workout'
     or coalesce(p_setup->'raceRules'->>'recordingDevice','any')<>'any') then
   raise exception 'Exercise scoring requires a workout-based single event';
 end if;
 if jsonb_typeof(p_setup) is distinct from 'object'
 or (p_setup ? 'raceRules' and (
     jsonb_typeof(p_setup->'raceRules')<>'object'
     or coalesce(p_setup->'raceRules'->>'discipline','workout')
        not in ('sprint','workout','distance','duration','laps')
     or coalesce(p_setup->'raceRules'->>'sprintMode','mass_start')
        not in ('mass_start','relay','staggered')
     or coalesce(p_setup->'raceRules'->>'recordingDevice','any')
        not in ('any','apple_watch','iphone')
     or coalesce(p_setup->'raceRules'->>'lapVerification','gps')
        not in ('gps','supervised')
     or coalesce((p_setup->'raceRules'->>'targetDistanceMeters')::integer,100)
        not between 100 and 100000
     or coalesce((p_setup->'raceRules'->>'targetDurationSeconds')::integer,60)
        not between 10 and 86400
     or coalesce((p_setup->'raceRules'->>'lapCount')::integer,3)
        not between 1 and 500
     or coalesce((p_setup->'raceRules'->>'countdownSeconds')::integer,10)
        not between 5 and 30
     or length(coalesce(p_setup->'raceRules'->>'equipmentRules',''))>350
     or length(coalesce(p_setup->'raceRules'->>'lapCourseName',''))>120
     or (p_setup->'raceRules'->>'discipline'='laps' and
         length(btrim(coalesce(p_setup->'raceRules'->>'lapCourseName','')))=0)
     or (p_setup->'raceRules'->>'discipline'='sprint'
         and not ('running'=any(p_allowed_activities)))
 )) or (coalesce((p_setup->>'singleEventMode')::boolean,false)
     and (p_format<>'league' or coalesce(array_length(p_invitees,1),0)<(case when p_setup->'raceRules'->>'duelMode'='true' then 1 else 2 end)))
 or (p_setup ? 'raceRules' and (
    coalesce(p_setup->'raceRules'->>'recordingDevice','any')<>'any'
    or (p_setup->'raceRules'->>'discipline'='sprint' and
        (coalesce(p_setup->'raceRules'->>'sprintMode','mass_start')<>'mass_start'
         or coalesce(p_setup->'raceRules'->>'sprintTarget','distance')='route'))
    or (p_setup->'raceRules'->>'discipline'='laps' and
        coalesce(p_setup->'raceRules'->>'lapVerification','supervised')='gps')
 ))
 or coalesce(p_setup->>'unlock','interval') not in ('interval','everyone_finished','all_at_start')
 or coalesce(p_setup->>'unit','day') not in ('minute','hour','day','month')
 or coalesce((p_setup->>'every')::int,7) not between 1 and 10080
 or coalesce((p_setup->>'invitationDays')::integer,3) not between 1 and 30
 or coalesce(p_setup->>'unansweredPolicy','cancel') not in ('cancel','continue','replace')
 or coalesce(p_setup->>'startMode','manual') not in ('manual','when_ready','scheduled')
 or (coalesce(p_setup->>'startMode','manual')='scheduled'
     and nullif(p_setup->>'startsAt','') is null)
 or coalesce(p_setup->>'environment','any') not in ('any','outdoor','gym')
 or (coalesce(p_setup->>'environment','any')='outdoor'
    and not (p_allowed_activities && array['running','walking','hiking']))
 or (coalesce(p_setup->>'environment','any')='gym'
    and not ('strength'=any(p_allowed_activities)))
 or length(coalesce(p_setup->>'meetingPlace',''))>240
 or ((p_setup ? 'meetingLat') <> (p_setup ? 'meetingLon'))
 or (p_setup ? 'meetingLat' and
   ((p_setup->>'meetingLat')::numeric not between -90 and 90 or
    (p_setup->>'meetingLon')::numeric not between -180 and 180))
 or coalesce(p_setup->>'invitationPermission','admin') not in ('admin','participants')
 or coalesce(p_setup->>'joinApproval','admin') not in ('open','participants','admin')
 or (p_setup->>'startsAt')::timestamptz > clock_timestamp()+interval '366 days'
 or (p_setup->>'startsAt')::timestamptz < clock_timestamp()-interval '1 minute'
 or greatest(length(coalesce(p_setup->>'allowed','')),length(coalesce(p_setup->>'prohibited','')),
 length(coalesce(p_setup->>'firstPrize','')),length(coalesce(p_setup->>'secondPrize','')),
 length(coalesce(p_setup->>'thirdPrize','')),length(coalesce(p_setup->>'loserConsequence','')))>500
 then raise exception 'Invalid competition settings'; end if;
 -- League: two people allowed; Cup: minimum four including organizer.
 if (p_format='cup' and coalesce(array_length(p_invitees,1),0)<3)
     or (p_format in ('league','groups') and coalesce(array_length(p_invitees,1),0)<1) then
   raise exception 'Liga needs two; cup needs four accepted participants';
 end if;
 v:=public.athlth_tournament_create_accepted_rules(
 p_title,p_format,p_club,p_season,p_group_size,p_qualifiers,p_invitees,
 p_warmup_titles,p_exercise_mode,p_exercise_count,p_proposals_close,
 p_votes_close,p_approve_player_changes,p_allowed_activities,p_rules_authority,
 p_cadence_days,p_completion_hours,p_rotation_mode,p_rest_weekdays,
 p_proof_mode,p_public_results,p_allow_extensions,p_win_points,p_draw_points);
 update public.athlth_tournaments
 set single_event_mode=coalesce((p_setup->>'singleEventMode')::boolean,false),
 planned_starts_at=(p_setup->>'startsAt')::timestamptz,
 invitation_days=coalesce((p_setup->>'invitationDays')::integer,3),
 unanswered_policy=coalesce(p_setup->>'unansweredPolicy','cancel'),
 allow_feed_post=coalesce((p_setup->>'allowFeedPost')::boolean,true),
 start_mode=coalesce(p_setup->>'startMode','manual'),
 required_environment=coalesce(p_setup->>'environment','any'),
 meeting_place=nullif(btrim(p_setup->>'meetingPlace'),''),
 meeting_lat=(p_setup->>'meetingLat')::double precision,
 meeting_lon=(p_setup->>'meetingLon')::double precision,
 race_rules=coalesce(p_setup->'raceRules',race_rules),
 release_mode=coalesce(p_setup->>'unlock','interval'),
 release_every=coalesce((p_setup->>'every')::int,7),
 release_unit=coalesce(p_setup->>'unit','day'),
 invitation_permission=coalesce(p_setup->>'invitationPermission','admin'),
 join_approval=coalesce(p_setup->>'joinApproval','admin'),
 allowed_actions=coalesce(p_setup->>'allowed',''),
 prohibited_actions=coalesce(p_setup->>'prohibited',''),
 prize_first=coalesce(p_setup->>'firstPrize',''),
 prize_second=coalesce(p_setup->>'secondPrize',''),
 prize_third=coalesce(p_setup->>'thirdPrize',''),
 loser_consequence=coalesce(p_setup->>'loserConsequence','')
 where id=v and owner_id=auth.uid() and status='inviting';
 if not found then raise exception 'Competition was not configured'; end if;
 update public.athlth_tournament_entries e
 set invited_at=coalesce(e.invited_at,clock_timestamp()),
     expires_at=coalesce(e.invited_at,clock_timestamp())+
         make_interval(days=>coalesce((p_setup->>'invitationDays')::integer,3))
 where e.tournament_id=v and e.response='invited';
 if p_setup ? 'selectedExerciseIDs' and p_setup ? 'coachExerciseIDs' then raise exception 'Choose one exercise list'; end if;
 selected_ids:=coalesce(p_setup->'selectedExerciseIDs',p_setup->'coachExerciseIDs');
 if selected_ids is not null then
   if p_exercise_mode <> 'owner'
      or jsonb_typeof(selected_ids)<>'array'
      or jsonb_array_length(selected_ids) not between 1 and 12 then
       raise exception 'Invalid Coach exercise proposal';
   end if;
   for v_exercise in
       select value::uuid as id, ordinality::integer as position
       from jsonb_array_elements_text(selected_ids)
            with ordinality
   loop
       if exists(
         select 1 from public.athlth_tournament_activity_templates item
         where item.id=v_exercise.id and item.is_active
           and item.activity_type=any(p_allowed_activities)
       ) then
         insert into public.athlth_tournament_exercise_candidates(
           tournament_id,activity_template_id,suggested_by,selected_position
         ) values(v,v_exercise.id,auth.uid(),v_exercise.position);
       elsif p_setup ? 'selectedExerciseIDs' and 'strength'=any(p_allowed_activities)
         and exists(select 1 from public.exercise_catalog e where e.id=v_exercise.id and e.is_published
           and e.category in ('strength','core','strength-endurance','carry','conditioning'))
       then
         insert into public.athlth_tournament_exercise_candidates(
           tournament_id,exercise_id,suggested_by,selected_position
         ) values(v,v_exercise.id,auth.uid(),v_exercise.position);
       else raise exception 'Selected exercise is not available in the chosen branches'; end if;
       v_count:=v_count+1;
   end loop;
   if v_count<>p_exercise_count then
     raise exception 'Coach exercise count mismatch';
   end if;
   update public.athlth_tournaments
      set exercise_selection_finalized_at=clock_timestamp()
      where id=v and owner_id=auth.uid();
 end if;
 return v;
end;
$function$;

do $$
begin
 if private.athlth_manual_strength_metric('fastestReps') is distinct from 'fastest_time'
    or private.athlth_manual_strength_metric('relativeStrength') is distinct from 'ratio' then raise exception 'manual metric contract'; end if;
 if (select points from private.athlth_exercise_points('{"scoringMode":"winner"}'::jsonb,'fastest_time',
   '00000000-0000-0000-0000-000000000001'::uuid,
   '{"00000000-0000-0000-0000-000000000002":20,"00000000-0000-0000-0000-000000000003":30}'::jsonb,2)
   where user_id='00000000-0000-0000-0000-000000000002'::uuid) is distinct from 1 then raise exception 'fastest attempt points'; end if;
end; $$;;
