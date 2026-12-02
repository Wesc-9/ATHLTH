-- Extend the canonical strength contract to league/cup fixture results.
-- Only source-registered static holds may use the time-only catalog marker.
alter table public.exercise_catalog add column if not exists competition_hold_only boolean not null default false;
CREATE OR REPLACE FUNCTION private.athlth_manual_strength_publication_valid(p_setup jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare rules jsonb:=p_setup->'raceRules'; selected jsonb:=p_setup->'selectedExerciseIDs';
 items jsonb:=rules->'measureDrafts'; item jsonb; exercise uuid; seen uuid[]:=array[]::uuid[];
begin
 if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 12
    or jsonb_typeof(selected) is distinct from 'array' or jsonb_array_length(selected) not between 1 and 12
    or (select count(distinct lower(x.id)) from jsonb_array_elements_text(selected) x(id))<>jsonb_array_length(selected)
    or (coalesce(p_setup->>'singleEventMode','false')='true' and rules->>'exerciseScoringVersion' is distinct from '2')
    or (coalesce(p_setup->>'singleEventMode','false')='false' and rules->>'exerciseScoringVersion' is not null)
    or rules->>'discipline' is distinct from 'workout'
    or coalesce(rules->>'scoringMode','ranking') not in ('ranking','winner','completion')
    or coalesce(rules->>'recordingDevice','any')<>'any'
    or coalesce(p_setup->>'singleEventMode','false') not in ('true','false') then return false; end if;
 for item in select value from jsonb_array_elements(items) loop
   if jsonb_typeof(item) is distinct from 'object' or item->>'activity' is distinct from 'strength'
      or private.athlth_manual_strength_metric(item->>'measure') is null
      or nullif(item->>'routeID','') is not null
      or coalesce(length(item->>'executionRules'),0)>500
      or coalesce(length(item->>'libraryName'),0) not between 1 and 240
      or coalesce((item->>'attempts')::integer,0) not between 1 and 10
      or coalesce((item->>'pointsWeight')::integer,0) not between 1 and 5
      or coalesce((item->>'repetitions')::integer,0) not between 1 and 1000
      or coalesce((item->>'kilograms')::numeric,0) not between 0.1 and 1000
      or coalesce((item->>'durationSeconds')::integer,0) not between 1 and 86400
      or coalesce(item->>'loadMode','individual') not in ('individual','shared','bodyweight')
      or coalesce(item->>'loadBasis','totalKilograms') not in ('totalKilograms','kilogramsPerHand','machineStackKilograms')
      or (item->>'measure'='volume' and item->>'loadMode'='bodyweight')
      then return false; end if;
   exercise:=(item->>'libraryID')::uuid;
   if exercise is null or exercise=any(seen)
      or not exists(select 1 from jsonb_array_elements_text(selected) x(id) where x.id::uuid=exercise)
      or not exists(select 1 from public.exercise_catalog e where e.id=exercise and e.is_published
         and e.category in ('strength','core','strength-endurance','carry','conditioning')
         and e.competition_hold_only=(item->>'measure'='holdTime'))
      or (rules->'exerciseWeights'->>exercise::text)::integer is distinct from (item->>'pointsWeight')::integer
      then return false; end if;
   seen:=array_append(seen,exercise);
 end loop;
 return true;
exception when invalid_text_representation or numeric_value_out_of_range or invalid_parameter_value then return false;
end;
$function$;

CREATE OR REPLACE FUNCTION private.athlth_single_event_exercise_definitions(p_tournament uuid)
 RETURNS TABLE(candidate_id uuid, title text, metric text, target_value numeric, activity text, sort_order integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select c.id,coalesce(a.title,e.name),case when e.competition_hold_only and rule.value->>'measure' is distinct from 'holdTime' then 'unsupported_hold'
          else coalesce(private.athlth_manual_strength_metric(rule.value->>'measure'),a.metric,'repetitions') end,a.target_value,
        coalesce(a.activity_type,'strength'),c.selected_position::integer
 from public.athlth_tournament_exercise_candidates c
 left join public.athlth_tournament_activity_templates a on a.id=c.activity_template_id
 left join public.exercise_catalog e on e.id=c.exercise_id
 left join lateral (select private.athlth_shared_manual_strength_rule(c.tournament_id,c.id) value) rule on true
 where c.tournament_id=p_tournament and c.selected_position is not null
   and (a.id is not null or e.id is not null)
 order by c.selected_position,c.id;
$function$;

CREATE OR REPLACE FUNCTION private.athlth_competition_start_internal(p_tournament uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_actor uuid := auth.uid();
    v_t public.athlth_tournaments%rowtype;
    v_members uuid[];
    v_count integer;
    v_pending integer;
    v_groups integer;
    v_group integer;
    v_group_members uuid[];
    v_warmups integer;
    v_index integer;
begin
    select * into v_t from public.athlth_tournaments
    where id=p_tournament for update;
    if not found or not v_t.competition_settings_applied then
        raise exception 'Not a configured competition';
    end if;
    if v_actor is not null then
       if v_actor<>v_t.owner_id or v_t.start_mode<>'manual' then
          raise exception 'Only the organizer can start manual competitions';
       end if;
    elsif v_t.start_mode='manual' then
       raise exception 'Manual competitions need an organizer';
    end if;
    if v_t.start_mode='scheduled' and
       (v_t.planned_starts_at is null or clock_timestamp()<v_t.planned_starts_at) then
       raise exception 'Scheduled start time is not reached';
    end if;
    if v_t.unanswered_policy='replace' and v_t.replacement_until is not null
    then raise exception 'Finish replacement before starting'; end if;
    if nullif(v_t.race_rules->>'competitionEndsAt','')::timestamptz <= clock_timestamp()+make_interval(secs=>coalesce((v_t.race_rules->>'countdownSeconds')::integer,10)) then
        raise exception 'Competition end is before the start signal';
    end if;
    if v_t.status<>'inviting' then
        raise exception 'Tournament is not awaiting invitations';
    end if;
    if v_t.rules_confirmed_at is null then
       raise exception 'Group rules must be approved before starting';
    end if;
    if v_t.race_rules ? 'scoringMode' and exists (
       select 1 from private.athlth_single_event_exercise_definitions(p_tournament) d
       join public.athlth_tournament_exercise_candidates c on c.id=d.candidate_id
       where d.metric not in ('distance','duration','repetitions','time','kilograms','volume','ratio','fastest_time') or
         (v_t.race_rules->>'scoringMode' in ('target','closest') and
          not coalesce(v_t.race_rules->'scoringGoals','{}') ? coalesce(c.activity_template_id,c.exercise_id)::text)
    ) then raise exception 'Exercise does not have a supported measurement or goal'; end if;
    if v_t.exercise_selection_finalized_at is null or
       (select count(*) from public.athlth_tournament_exercise_candidates
        where tournament_id=p_tournament and selected_position is not null)
         <> v_t.exercise_count then
        raise exception 'Finalize the exercise list before starting';
    end if;
    if exists(
        select 1 from public.athlth_tournament_entries e
        where e.tournament_id=p_tournament and e.response='accepted'
          and (e.is_ready is not true or e.removed_at is not null
              or e.agreed_rule_version is distinct from v_t.rule_version)
    ) then
        raise exception 'All accepted participants must press Ready';
    end if;
    select count(*) into v_pending from public.athlth_tournament_entries
    where tournament_id=p_tournament and response='invited';
    if v_pending<>0 then
        raise exception 'Wait for every invited athlete to respond';
    end if;
    -- Fair, tamper-resistant draw. The organizer is NOT automatically
    -- assigned the first seed or any potential bye.
    select array_agg(user_id order by draw_key,user_id) into v_members
    from (
        select user_id, random() as draw_key
        from public.athlth_tournament_entries
        where tournament_id=p_tournament and response='accepted'
    ) shuffled;
    v_count := coalesce(array_length(v_members,1),0);
    if (v_t.format='cup' and v_count<4)
       or (v_t.format in ('league','groups') and v_count<2)
    then raise exception 'League requires two; cup requires four accepted athletes'; end if;
    if v_t.race_rules->>'duelMode'='true' and v_count<>2 then
        raise exception 'Duel requires exactly two ready athletes';
    end if;
    if v_t.single_event_mode and v_t.race_rules->>'duelMode' is distinct from 'true' and v_count<3 then
        raise exception 'A single event requires at least three ready athletes';
    end if;
    for v_index in 1..v_count loop
        update public.athlth_tournament_entries
           set draw_position=v_index
         where tournament_id=p_tournament
           and user_id=v_members[v_index];
    end loop;

    if v_t.format='groups' and v_count<=v_t.group_size then
        raise exception 'Choose more athletes than one group, or use league';
    end if;
    select count(*) into v_warmups from public.athlth_tournament_practice
    where tournament_id=p_tournament;
    if v_warmups>0 then
        perform private.athlth_schedule_round_robin(
            p_tournament,v_members,'warmup',null,v_warmups
        );
    end if;
    if v_t.single_event_mode then
        if v_t.race_rules->>'exerciseScoringVersion' in ('1','2') and (
          v_t.race_rules->>'discipline' is distinct from 'workout'
          or coalesce(v_t.race_rules->>'recordingDevice','any')<>'any'
          or v_t.exercise_count<1
          or (select count(*) from private.athlth_single_event_exercise_definitions(p_tournament))<>v_t.exercise_count
          or exists(select 1 from private.athlth_single_event_exercise_definitions(p_tournament) d
             where d.metric not in ('distance','duration','repetitions','time','kilograms','volume','ratio','fastest_time')
                or not (d.activity=any(v_t.allowed_activities)))
        ) then raise exception 'Finalize a valid exercise scoring list before starting'; end if;
        update public.athlth_tournaments
        set status='active',started_at=clock_timestamp(),
            rules_frozen_at=clock_timestamp(),
            race_signal_at=clock_timestamp()+make_interval(
              secs=>coalesce((v_t.race_rules->>'countdownSeconds')::integer,10))
        where id=p_tournament;
        insert into public.athlth_tournament_audit(
            tournament_id,actor_id,event,info)
        values(p_tournament,coalesce(v_actor,v_t.owner_id),'started',
          jsonb_build_object('accepted',v_count,'single_event',true));
        return;
    elsif v_t.format='league' then
        perform private.athlth_schedule_round_robin(
            p_tournament,v_members,'league',null,null
        );
    elsif v_t.format='groups' then
        v_groups := ceil(v_count::numeric / v_t.group_size)::integer;
        if v_count<2*v_groups or
           v_t.qualifiers_per_group>floor(v_count::numeric/v_groups) then
            raise exception 'Group size or qualifiers would create an unfair one-person group';
        end if;
        for v_index in 1..v_count loop
            update public.athlth_tournament_entries
               set group_index=(v_index-1) % v_groups
             where tournament_id=p_tournament
               and user_id=v_members[v_index];
        end loop;
        for v_group in 0..(v_groups-1) loop
            select array_agg(user_id order by draw_position) into v_group_members
            from public.athlth_tournament_entries
            where tournament_id=p_tournament and response='accepted'
              and group_index=v_group;
            perform private.athlth_schedule_round_robin(
                p_tournament,v_group_members,'group',v_group,null
            );
        end loop;
    else
        perform private.athlth_schedule_knockout(
            p_tournament,v_members,'cup',1
        );
    end if;
    update public.athlth_tournaments
    set status='active',started_at=now(),rules_frozen_at=now() where id=p_tournament;
    insert into public.athlth_tournament_audit(
        tournament_id,actor_id,event,info
    ) values(p_tournament,coalesce(v_actor,v_t.owner_id),'started',
        jsonb_build_object('accepted',v_count,'warmups',v_warmups));
end;
$function$;

CREATE OR REPLACE FUNCTION public.athlth_tournament_submit_measured_exercise(p_match_exercise uuid, p_score numeric, p_evidence_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.athlth_tournament_match_exercises%rowtype; t public.athlth_tournaments%rowtype; d record; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into s from public.athlth_tournament_match_exercises where id=p_match_exercise for update;
 if not found then raise exception 'Exercise not found'; end if;
 select * into t from public.athlth_tournaments where id=s.tournament_id;
 if not (t.race_rules ? 'scoringMode') or t.proof_mode<>'opponent' then raise exception 'Measured scoring not enabled'; end if;
 select * into d from private.athlth_single_event_exercise_definitions(t.id) where candidate_id=s.candidate_id;
 if not found or private.athlth_shared_manual_strength_rule(t.id,s.candidate_id) is not null
    or d.metric not in ('distance','duration','repetitions','time')
    or p_score is null or p_score not between 0 and 100000000
    or (d.metric='distance' and p_score<=0) or (d.metric='repetitions' and p_score<>trunc(p_score))
 then raise exception 'Invalid measured result'; end if;
 if exists(select 1 from public.athlth_tournament_exercise_completions r where r.match_exercise_id=s.id and r.user_id=actor and r.review_status<>'disputed')
 then raise exception 'Result already submitted'; end if;
 -- A rejected result can be corrected during the original submission window.
 delete from public.athlth_tournament_exercise_completions r where r.match_exercise_id=s.id and r.user_id=actor and r.review_status='disputed';
 perform private.athlth_tournament_record_completion(s.id,p_evidence_note,null);
 update public.athlth_tournament_exercise_completions r set measured_score=p_score where r.match_exercise_id=s.id and r.user_id=actor;
 if not found then raise exception 'Measurement was not saved'; end if;
end;$function$;

create or replace function public.athlth_tournament_submit_manual_strength(p_match_exercise uuid,p_attempts jsonb,p_evidence_note text)
returns void language plpgsql security definer set search_path='' as $$
declare s public.athlth_tournament_match_exercises%rowtype; t public.athlth_tournaments%rowtype;
 actor uuid:=auth.uid(); locked_rule jsonb; actual numeric;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into s from public.athlth_tournament_match_exercises where id=p_match_exercise for update;
 if not found then raise exception 'Exercise not found'; end if;
 select * into t from public.athlth_tournaments where id=s.tournament_id;
 if not found or t.single_event_mode or t.status<>'active' or t.proof_mode<>'opponent'
    or not (t.race_rules ? 'scoringMode')
    or not exists(select 1 from public.athlth_tournament_entries x where x.tournament_id=t.id and x.user_id=actor
       and x.response='accepted' and x.removed_at is null and x.is_ready and x.agreed_rule_version=t.rule_version)
 then raise exception 'Not an eligible participant'; end if;
 locked_rule:=private.athlth_shared_manual_strength_rule(t.id,s.candidate_id);
 if locked_rule is null then raise exception 'No manual strength rule'; end if;
 actual:=private.athlth_manual_strength_best_attempt(locked_rule,p_attempts);
 if actual is null then raise exception 'Attempts do not match the agreed rule'; end if;
 if exists(select 1 from public.athlth_tournament_exercise_completions r where r.match_exercise_id=s.id and r.user_id=actor and r.review_status<>'disputed')
 then raise exception 'Result already submitted'; end if;
 delete from public.athlth_tournament_exercise_completions r where r.match_exercise_id=s.id and r.user_id=actor and r.review_status='disputed';
 perform private.athlth_tournament_record_completion(s.id,coalesce(nullif(btrim(p_evidence_note),''),'Manuelt registrert · tillitsbasert'),null);
 update public.athlth_tournament_exercise_completions r set measured_score=actual where r.match_exercise_id=s.id and r.user_id=actor;
 if not found then raise exception 'Measurement was not saved'; end if;
end;
$$;
revoke all on function public.athlth_tournament_submit_manual_strength(uuid,jsonb,text) from public,anon;
grant execute on function public.athlth_tournament_submit_manual_strength(uuid,jsonb,text) to authenticated;;
