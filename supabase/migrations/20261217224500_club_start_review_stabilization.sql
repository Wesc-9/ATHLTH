-- Club-specific readiness and result closure. Preserve the normal Arena gates.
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
    v_club_ready boolean;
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
    -- Club participants who accepted the exact rules but are absent remain
    -- on the roster. The normal exercise deadline records their missed result.
    select exists(select 1 from public.arena_club_event_links l
      join public.arena_club_match_proposals p on p.id=l.match_id
      where l.tournament_id=p_tournament and l.approved_at is not null
        and p.status='accepted' and p.schedule_state<>'cancelled'
        and v_t.start_mode='scheduled' and private.arena_club_event_roster_matches(p.id,p_tournament)) into v_club_ready;
    if exists(
        select 1 from public.athlth_tournament_entries e
        where e.tournament_id=p_tournament and e.response='accepted'
          and ((not v_club_ready and e.is_ready is not true) or e.removed_at is not null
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
   if not exists(select 1 from private.athlth_shared_event_scores r where r.tournament_id=t.id and r.state='approved')
     and not exists(select 1 from public.arena_club_event_links l where l.tournament_id=t.id and l.approved_at is not null) then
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
              jsonb_object_agg(x.candidate_id::text,x.scores->pts.user_id::text) as scores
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

create or replace function private.arena_club_engine_can_reveal(p_tournament uuid,p_candidate uuid,p_user uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select not exists(select 1 from public.arena_club_event_links l where l.tournament_id=p_tournament)
 or (p_user=auth.uid() and exists(select 1 from public.arena_club_event_links l join public.arena_club_match_roster r on r.match_id=l.match_id
  where l.tournament_id=p_tournament and r.user_id=p_user and r.club_id=private.arena_club_viewer_side(l.match_id)))
 or exists(select 1 from public.arena_club_event_links l
  join public.athlth_tournaments t on t.id=l.tournament_id
  where l.tournament_id=p_tournament and l.approved_at is not null and
  (t.status='completed' or (
   t.owner_id=auth.uid() and not exists(select 1 from public.athlth_tournament_entries e
    where e.tournament_id=p_tournament and e.response='accepted' and e.removed_at is null
      and not exists(select 1 from private.athlth_shared_event_scores s
       where s.tournament_id=p_tournament and s.candidate_id=p_candidate and s.user_id=e.user_id
         and s.state in ('submitted','approved','missed','rejected'))))))
$$;

CREATE OR REPLACE FUNCTION public.athlth_shared_event_state(p_tournament uuid)
 RETURNS TABLE(candidate_id uuid, title text, metric text, target_value numeric, activity text, sort_order integer, opens_at timestamp with time zone, deadline_at timestamp with time zone, user_id uuid, progress text, score numeric, evidence_note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament;
 if not found or not t.single_event_mode or t.race_rules->>'exerciseScoringVersion' is distinct from '2'
    or not private.athlth_tournament_can_view(t.id) then raise exception 'Competition not accessible'; end if;
 return query select d.candidate_id,d.title,d.metric,d.target_value,d.activity,d.sort_order,
  s.opens_at,s.deadline_at,e.user_id,case when not private.arena_club_engine_can_reveal(t.id,d.candidate_id,e.user_id) then 'pending' when r.state='approved' and r.auto_approved then 'auto_approved' else coalesce(r.state,'pending') end,
  case when private.arena_club_engine_can_reveal(t.id,d.candidate_id,e.user_id) and visible.ok and (e.user_id=actor or (not exists(select 1 from public.athlth_tournament_entries participant
      where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
        and not exists(select 1 from private.athlth_shared_event_scores finished
          where finished.tournament_id=t.id and finished.candidate_id=d.candidate_id
            and finished.user_id=participant.user_id and ((finished.state in ('submitted','approved') and finished.score is not null)
              or (finished.state in ('missed','rejected') and exists(select 1 from public.arena_club_event_links l where l.tournament_id=t.id and l.approved_at is not null))))))) then r.score end,
  case when private.arena_club_engine_can_reveal(t.id,d.candidate_id,e.user_id) and visible.ok and t.status<>'completed' and (e.user_id=actor or (not exists(select 1 from public.athlth_tournament_entries participant
      where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
        and not exists(select 1 from private.athlth_shared_event_scores finished
          where finished.tournament_id=t.id and finished.candidate_id=d.candidate_id
            and finished.user_id=participant.user_id and ((finished.state in ('submitted','approved') and finished.score is not null)
              or (finished.state in ('missed','rejected') and exists(select 1 from public.arena_club_event_links l where l.tournament_id=t.id and l.approved_at is not null))))))) then r.evidence_note end
 from private.athlth_single_event_exercise_definitions(t.id) d
 left join private.athlth_shared_event_slots s on s.tournament_id=t.id and s.candidate_id=d.candidate_id
 cross join public.athlth_tournament_entries e
 left join private.athlth_shared_event_scores r on r.tournament_id=t.id and r.candidate_id=d.candidate_id and r.user_id=e.user_id
 cross join lateral (select (e.user_id=actor or t.status='completed' and r.state='approved'
   or (t.race_rules->>'duelMode' is distinct from 'true' and t.owner_id=actor)
   or (t.race_rules->>'duelMode'='true' and exists(select 1 from private.athlth_shared_event_scores own
      where own.tournament_id=t.id and own.candidate_id=d.candidate_id and own.user_id=actor and own.state in ('submitted','approved','missed')))) ok) visible
 where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null order by d.sort_order,e.seed;
end;$function$;

CREATE OR REPLACE FUNCTION public.athlth_shared_event_review(p_tournament uuid, p_candidate uuid, p_athlete uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' or t.race_rules->>'exerciseScoringVersion' is distinct from '2'
 then raise exception 'Competition is not active'; end if;
 if t.race_rules->>'duelMode'='true' then
   if actor=p_athlete or not exists(select 1 from public.athlth_tournament_entries e
      where e.tournament_id=t.id and e.user_id=actor and e.response='accepted' and e.removed_at is null)
   or not exists(select 1 from private.athlth_shared_event_scores own where own.tournament_id=t.id
      and own.candidate_id=p_candidate and own.user_id=actor and own.state in ('submitted','approved','missed'))
   then raise exception 'Submit your own result before reviewing your opponent'; end if;
 elsif actor<>t.owner_id then raise exception 'Only the organizer can review'; end if;
 if exists(select 1 from private.athlth_single_event_exercise_definitions(t.id) d
       where d.candidate_id=p_candidate)
    and exists(select 1 from public.athlth_tournament_entries participant
       where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
         and not exists(select 1 from private.athlth_shared_event_scores finished
           where finished.tournament_id=t.id and finished.candidate_id=p_candidate and finished.user_id=participant.user_id
             and ((finished.state in ('submitted','approved') and finished.score is not null)
               or (finished.state in ('missed','rejected') and exists(select 1 from public.arena_club_event_links l where l.tournament_id=t.id and l.approved_at is not null)))))
 then raise exception 'All athletes must submit before exercise results are reviewed'; end if;
 update private.athlth_shared_event_scores r set state=case when p_approve then 'approved' else 'rejected' end
 where r.tournament_id=t.id and r.candidate_id=p_candidate and r.user_id=p_athlete and r.state='submitted';
 if not found then raise exception 'No pending result'; end if;
 perform private.athlth_shared_event_tick(t.id);
end;$function$;

-- No public grants are introduced. Check the precise calculations in the
-- disposable migration replay, including combination cases.
do $$ declare net numeric; begin
 if private.arena_club_duel_points(100,90,false,true,true)<>2 then raise exception 'Captain win'; end if;
 if private.arena_club_duel_points(null,90,false,true,true)<>0 then raise exception 'Absent captain'; end if;
 if private.arena_club_duel_points(90,90,false,true,true)<>1 then raise exception 'Captain tie'; end if;
 net:=private.arena_club_duel_points(100,90,false,true,true)*5::numeric/4 + 2 - 1;
 if net<>3.5 then raise exception 'Combined captain handicap MVP card'; end if;
 if private.arena_club_adjust_measurement(1200,10,true)<>1320 then raise exception 'Elapsed time penalty'; end if;
 if private.arena_club_adjust_measurement(100,10,false)<>90 then raise exception 'Weight penalty'; end if;
end $$;
