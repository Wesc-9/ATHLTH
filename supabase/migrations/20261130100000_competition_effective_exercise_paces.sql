CREATE OR REPLACE FUNCTION private.competition_effective_exercise_paces(p_tournament uuid)
 RETURNS TABLE(candidate_id uuid, user_id uuid, seconds_per_km double precision)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select c.id,e.user_id,
 case when x.user_id is not null then x.seconds_per_km else g.seconds_per_km end
 from public.athlth_tournaments t
 join public.athlth_competition_pace_options o on o.tournament_id=t.id
 join public.athlth_tournament_exercise_candidates c on c.tournament_id=t.id
 join public.athlth_tournament_activity_templates a on a.id=c.activity_template_id
 join public.athlth_tournament_entries e on e.tournament_id=t.id
 left join public.athlth_competition_exercise_pace_goals x on x.tournament_id=t.id and x.candidate_id=c.id and x.user_id=e.user_id
 left join public.athlth_competition_pace_goals g on g.tournament_id=t.id and g.user_id=e.user_id
 where t.id=p_tournament and t.status<>'cancelled' and c.selected_position is not null
 and a.activity_type='running' and e.removed_at is null and e.response in ('accepted','invited')
 and (x.user_id is not null or g.user_id is not null)
 and auth.uid() is not null
 and exists(select 1 from public.athlth_tournament_entries me where me.tournament_id=t.id and me.user_id=auth.uid() and me.removed_at is null and me.response in ('accepted','invited'))
 and (e.user_id=auth.uid() or (
 e.response='accepted' and (
 (coalesce(x.visibility,g.visibility)='visible' and o.mode<>'hidden')
 or (coalesce(x.visibility,g.visibility)='after_finish' and (
 t.status='completed' or (
 t.single_event_mode and t.status='active'
 and exists(select 1 from private.athlth_shared_event_scores s where s.tournament_id=t.id and s.candidate_id=c.id and s.user_id=e.user_id and s.state='approved')
 and not exists(select 1 from public.athlth_tournament_entries other
 where other.tournament_id=t.id and other.response='accepted' and other.removed_at is null
 and not exists(select 1 from private.athlth_shared_event_scores s where s.tournament_id=t.id and s.candidate_id=c.id and s.user_id=other.user_id and s.state='approved'))
 ))))))
$function$;
revoke all on function private.competition_effective_exercise_paces(uuid) from public,anon,authenticated;
grant execute on function private.competition_effective_exercise_paces(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.competition_effective_exercise_paces(p_tournament uuid)
 RETURNS TABLE(candidate_id uuid, user_id uuid, seconds_per_km double precision)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select * from private.competition_effective_exercise_paces(p_tournament);
$function$;
revoke all on function public.competition_effective_exercise_paces(uuid) from public,anon,authenticated;
grant execute on function public.competition_effective_exercise_paces(uuid) to authenticated;
