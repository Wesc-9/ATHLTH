-- Do not expose strength completion rows, including evidence, to other
-- users before both competitors independently submit their own result.
create or replace function private.athlth_strength_slot_result_released(p_slot uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((
   select case
     when not private.athlth_tournament_is_entrant(s.tournament_id) then false
     when not (t.race_rules ? 'scoringMode') then true
     when c.exercise_id is null and coalesce(a.activity_type,'') <> 'strength' then true
     else m.away_id is not null and
       exists(select 1 from public.athlth_tournament_exercise_completions x
         where x.match_exercise_id=s.id and x.user_id=m.home_id
           and x.review_status in ('submitted','approved') and x.measured_score is not null) and
       exists(select 1 from public.athlth_tournament_exercise_completions x
         where x.match_exercise_id=s.id and x.user_id=m.away_id
           and x.review_status in ('submitted','approved') and x.measured_score is not null)
   end
   from public.athlth_tournament_match_exercises s
   join public.athlth_tournament_matches m on m.id=s.match_id
   join public.athlth_tournaments t on t.id=s.tournament_id
   join public.athlth_tournament_exercise_candidates c on c.id=s.candidate_id
   left join public.athlth_tournament_activity_templates a on a.id=c.activity_template_id
   where s.id=p_slot
 ), false);
$$;
revoke all on function private.athlth_strength_slot_result_released(uuid) from public,anon;
grant execute on function private.athlth_strength_slot_result_released(uuid) to authenticated;
create policy strength_completion_sealed_until_both_submit
 on public.athlth_tournament_exercise_completions as restrictive for select to authenticated
 using (user_id=(select auth.uid()) or private.athlth_strength_slot_result_released(match_exercise_id));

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
  s.opens_at,s.deadline_at,e.user_id,case when r.state='approved' and r.auto_approved then 'auto_approved' else coalesce(r.state,'pending') end,
  case when visible.ok and (d.activity<>'strength' or e.user_id=actor or (not exists(select 1 from public.athlth_tournament_entries participant
      where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
        and not exists(select 1 from private.athlth_shared_event_scores finished
          where finished.tournament_id=t.id and finished.candidate_id=d.candidate_id
            and finished.user_id=participant.user_id and finished.state in ('submitted','approved') and finished.score is not null)))) then r.score end,
  case when visible.ok and t.status<>'completed' and (d.activity<>'strength' or e.user_id=actor or (not exists(select 1 from public.athlth_tournament_entries participant
      where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
        and not exists(select 1 from private.athlth_shared_event_scores finished
          where finished.tournament_id=t.id and finished.candidate_id=d.candidate_id
            and finished.user_id=participant.user_id and finished.state in ('submitted','approved') and finished.score is not null)))) then r.evidence_note end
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
       where d.candidate_id=p_candidate and d.activity='strength')
    and exists(select 1 from public.athlth_tournament_entries participant
       where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
         and not exists(select 1 from private.athlth_shared_event_scores finished
           where finished.tournament_id=t.id and finished.candidate_id=p_candidate and finished.user_id=participant.user_id
             and finished.state in ('submitted','approved') and finished.score is not null))
 then raise exception 'All athletes must submit before strength results are reviewed'; end if;
 update private.athlth_shared_event_scores r set state=case when p_approve then 'approved' else 'rejected' end
 where r.tournament_id=t.id and r.candidate_id=p_candidate and r.user_id=p_athlete and r.state='submitted';
 if not found then raise exception 'No pending result'; end if;
 perform private.athlth_shared_event_tick(t.id);
end;$function$;

CREATE OR REPLACE FUNCTION public.athlth_tournament_single_event_exercise_details(p_tournament uuid)
 RETURNS TABLE(user_id uuid, exercise_scores jsonb, evidence_note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament;
 if not found or not t.single_event_mode or t.race_rules->>'exerciseScoringVersion' is distinct from '1'
    or not private.athlth_tournament_can_view(t.id) then raise exception 'Competition not accessible'; end if;
 return query select r.user_id,r.exercise_scores,
   case when r.user_id=actor or t.owner_id=actor or t.race_rules->>'duelMode'='true' then r.evidence_note else null end
 from public.athlth_tournament_single_event_results r
 join public.athlth_tournament_entries e on e.tournament_id=r.tournament_id and e.user_id=r.user_id
 where r.tournament_id=t.id and r.exercise_scores is not null
   and e.response='accepted' and e.removed_at is null
   and (r.user_id=actor or not exists(select 1 from private.athlth_single_event_exercise_definitions(t.id) d where d.activity='strength')
      or not exists(select 1 from public.athlth_tournament_entries participant
       where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
         and not exists(select 1 from public.athlth_tournament_single_event_results finished
           where finished.tournament_id=t.id and finished.user_id=participant.user_id
             and finished.review_status in ('submitted','approved') and finished.exercise_scores is not null)))
   and (r.user_id=actor or
     (t.race_rules->>'duelMode' is distinct from 'true' and t.owner_id=actor) or
     (t.race_rules->>'duelMode'='true' and exists(select 1 from public.athlth_tournament_entries own
        where own.tournament_id=t.id and own.user_id=actor and own.response='accepted' and own.removed_at is null)
       and exists(select 1 from public.athlth_tournament_single_event_results own
        where own.tournament_id=t.id and own.user_id=actor and own.review_status in ('submitted','approved'))) or
     (t.status='completed' and r.review_status='approved'));
end;$function$;

CREATE OR REPLACE FUNCTION public.athlth_tournament_review_exercise(p_match_exercise uuid, p_athlete uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_slot public.athlth_tournament_match_exercises%rowtype;
 v_match public.athlth_tournament_matches%rowtype;
begin
 if v_user is null then raise exception 'Sign in required'; end if;
 select * into v_slot from public.athlth_tournament_match_exercises
   where id=p_match_exercise for update;
 if not found then raise exception 'Exercise not found'; end if;
 select * into v_match from public.athlth_tournament_matches
   where id=v_slot.match_id for update;
 if v_slot.state<>'pending' or
    not private.athlth_tournament_is_accepted(v_slot.tournament_id) or
    p_athlete not in (v_match.home_id,v_match.away_id) or
    v_user not in (v_match.home_id,v_match.away_id) or
    v_user=p_athlete then
   raise exception 'Only the other competing athlete can review completion';
 end if;
 if not private.athlth_strength_slot_result_released(p_match_exercise) then
   raise exception 'Both athletes must submit before reviewing a strength result';
 end if;
 update public.athlth_tournament_exercise_completions
    set review_status=case when p_approve then 'approved' else 'disputed' end,
        approved_by=case when p_approve then v_user else null end,
        approved_at=case when p_approve then now() else null end
  where match_exercise_id=p_match_exercise and user_id=p_athlete
    and review_status='submitted'
    and (measured_score is not null or not exists(select 1 from public.athlth_tournaments t where t.id=v_slot.tournament_id and t.race_rules ? 'scoringMode'));
 if not found then raise exception 'No pending workout proof to review'; end if;
 if not p_approve and not exists(select 1 from public.athlth_tournaments t where t.id=v_slot.tournament_id and t.race_rules ? 'scoringMode') then
   update public.athlth_tournament_match_exercises
     set state='disputed',resolved_at=now() where id=p_match_exercise;
   update public.athlth_tournament_matches
     set status='disputed' where id=v_match.id and status='scheduled';
 end if;
 insert into public.athlth_tournament_audit(
    tournament_id,actor_id,event,info
 ) values(v_slot.tournament_id,v_user,
     case when p_approve then 'exercise_proof_approved'
          else 'exercise_proof_disputed' end,
     jsonb_build_object('slot',p_match_exercise,'athlete',p_athlete));
end;
$function$;

create or replace function private.athlth_legacy_strength_results_released(p_tournament uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((
   select case
     when not private.athlth_tournament_is_entrant(t.id) then false
     when t.race_rules->>'exerciseScoringVersion' is distinct from '1' then true
     when not exists(select 1 from private.athlth_single_event_exercise_definitions(t.id) d where d.activity='strength') then true
     else not exists(select 1 from public.athlth_tournament_entries participant
       where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
         and not exists(select 1 from public.athlth_tournament_single_event_results finished
           where finished.tournament_id=t.id and finished.user_id=participant.user_id
             and finished.review_status in ('submitted','approved') and finished.exercise_scores is not null))
   end
   from public.athlth_tournaments t where t.id=p_tournament
 ),false);
$$;
revoke all on function private.athlth_legacy_strength_results_released(uuid) from public,anon;
grant execute on function private.athlth_legacy_strength_results_released(uuid) to authenticated;
create policy strength_legacy_results_sealed_until_all_submit
 on public.athlth_tournament_single_event_results as restrictive for select to authenticated
 using (user_id=(select auth.uid()) or private.athlth_legacy_strength_results_released(tournament_id));
