-- Explicit auth guards at both public RPC boundaries. The private implementation
-- continues to check roster, accepted rule version, window and result identity.
create or replace function public.athlth_shared_event_submit(p_tournament uuid,p_candidate uuid,p_score numeric,p_evidence text,p_source_workout uuid default null)
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 perform private.athlth_shared_event_submit_impl(p_tournament,p_candidate,p_score,p_evidence,p_source_workout,null);
end;
$$;
revoke all on function public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid) from public,anon;
grant execute on function public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid) to authenticated;
create or replace function public.athlth_shared_event_submit_manual_strength(p_tournament uuid,p_candidate uuid,p_attempts jsonb,p_evidence text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 perform private.athlth_shared_event_submit_impl(p_tournament,p_candidate,null,
   coalesce(nullif(btrim(p_evidence),''),'Manuelt registrert · tillitsbasert'),null,p_attempts);
end;
$$;
revoke all on function public.athlth_shared_event_submit_manual_strength(uuid,uuid,jsonb,text) from public,anon;
grant execute on function public.athlth_shared_event_submit_manual_strength(uuid,uuid,jsonb,text) to authenticated;
-- Do not reveal relative rank through row ordering before the result is public.
CREATE OR REPLACE FUNCTION public.athlth_tournament_single_event_status(p_tournament uuid)
 RETURNS TABLE(user_id uuid, progress text, score numeric, rank bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; all_done boolean;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament;
 if not found or not t.single_event_mode or
    not private.athlth_tournament_can_view(t.id) then
     raise exception 'Competition not accessible'; end if;
 select not exists(select 1 from public.athlth_tournament_entries e
   where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
     and not exists(select 1 from public.athlth_tournament_single_event_results r
       where r.tournament_id=t.id and r.user_id=e.user_id
         and r.review_status='approved'))
 into all_done;
 return query
 with scores as (
  select e.user_id,e.response,e.is_ready,r.review_status,r.reported_score,
    case when t.race_rules->>'discipline'='sprint' and
                   t.race_rules->>'sprintTarget' is distinct from 'duration'
                 or t.race_rules->>'discipline'='distance'
                 or t.race_rules->>'discipline'='laps'
         then true else false end as lower_wins
  from public.athlth_tournament_entries e
  left join public.athlth_tournament_single_event_results r
   on r.tournament_id=e.tournament_id and r.user_id=e.user_id
  where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
 ), ranked as (
 select x.user_id,
    case when x.review_status='approved' then 'finished'
         when x.review_status='submitted' then 'awaiting_review'
         when x.review_status='rejected' then 'rejected'
         when not x.is_ready then 'not_ready' else 'waiting' end::text as p,
    x.reported_score,
    rank() over (order by
      (case when x.lower_wins then x.reported_score end) asc nulls last,
      (case when not x.lower_wins then x.reported_score end) desc nulls last
    ) as pos
  from scores x)
 select r.user_id,r.p,
  case when t.race_rules->>'exerciseScoringVersion'='1' and not all_done then null
       when all_done or r.user_id=auth.uid() or t.owner_id=auth.uid()
       then r.reported_score else null end,
  case when all_done then r.pos else null end
 from ranked r order by case when all_done then r.pos end nulls last, r.user_id;
end;$function$;
