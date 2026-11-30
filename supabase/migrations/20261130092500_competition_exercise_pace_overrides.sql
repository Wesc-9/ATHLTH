-- Optional personal overrides for selected running exercises.
-- A missing row inherits the tournament target. A NULL value explicitly disables it.
create table public.athlth_competition_exercise_pace_goals (
 tournament_id uuid not null references public.athlth_competition_pace_options(tournament_id) on delete cascade,
 candidate_id uuid not null references public.athlth_tournament_exercise_candidates(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 seconds_per_km double precision check(seconds_per_km between 60 and 3600),
 visibility text not null check(visibility in ('visible','after_finish','private')),
 primary key(tournament_id,candidate_id,user_id)
);
alter table public.athlth_competition_exercise_pace_goals enable row level security;
revoke all on public.athlth_competition_exercise_pace_goals from public,anon,authenticated;
grant select,insert,update,delete on public.athlth_competition_exercise_pace_goals to authenticated;
create policy exercise_pace_read on public.athlth_competition_exercise_pace_goals for select to authenticated using (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_exercise_pace_goals.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited'))
 and (user_id=(select auth.uid()) or (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_exercise_pace_goals.tournament_id and e.user_id=athlth_competition_exercise_pace_goals.user_id and e.removed_at is null and e.response='accepted')
 and ((visibility='visible' and exists(select 1 from public.athlth_competition_pace_options o where o.tournament_id=athlth_competition_exercise_pace_goals.tournament_id and o.mode<>'hidden'))
 or (visibility='after_finish' and exists(select 1 from public.athlth_tournaments t where t.id=athlth_competition_exercise_pace_goals.tournament_id and t.status='completed')))))
);
-- Reuse a single invoker predicate across write policies. It checks the
-- candidate's actual activity and membership, not a client-provided label.
create function private.can_edit_competition_exercise_pace(p_tournament uuid,p_candidate uuid,p_user uuid,p_visibility text)
returns boolean language sql stable security invoker set search_path='' as $$
 select p_user=(select auth.uid()) and exists (
 select 1 from public.athlth_tournament_entries e
 join public.athlth_tournaments t on t.id=e.tournament_id
 join public.athlth_competition_pace_options o on o.tournament_id=t.id
 join public.athlth_tournament_exercise_candidates c on c.tournament_id=t.id
 join public.athlth_tournament_activity_templates a on a.id=c.activity_template_id
 where t.id=p_tournament and c.id=p_candidate and c.selected_position is not null
 and a.activity_type='running' and t.status='inviting'
 and e.user_id=p_user and e.removed_at is null and e.response in ('accepted','invited')
 and (o.mode<>'hidden' or p_visibility<>'visible')
 );
$$;
revoke all on function private.can_edit_competition_exercise_pace(uuid,uuid,uuid,text) from public,anon,authenticated;
grant execute on function private.can_edit_competition_exercise_pace(uuid,uuid,uuid,text) to authenticated;
create policy exercise_pace_insert on public.athlth_competition_exercise_pace_goals for insert to authenticated with check (
 private.can_edit_competition_exercise_pace(tournament_id,candidate_id,user_id,visibility)
);
create policy exercise_pace_update on public.athlth_competition_exercise_pace_goals for update to authenticated using (
 private.can_edit_competition_exercise_pace(tournament_id,candidate_id,user_id,visibility)
) with check (
 private.can_edit_competition_exercise_pace(tournament_id,candidate_id,user_id,visibility)
);
create policy exercise_pace_delete on public.athlth_competition_exercise_pace_goals for delete to authenticated using (
 private.can_edit_competition_exercise_pace(tournament_id,candidate_id,user_id,visibility)
);
