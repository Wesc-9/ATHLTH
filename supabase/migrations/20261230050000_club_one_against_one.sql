-- «One against one» between two Clubs can be exactly that: one athlete from
-- each. Team average, total and best result still need at least two.

alter table public.arena_club_match_proposals
  drop constraint if exists arena_club_match_proposals_team_size_check,
  drop constraint if exists arena_club_match_proposals_check2;
alter table public.arena_club_match_proposals
  add constraint arena_club_match_proposals_team_size_check check (team_size between 1 and 20),
  add constraint arena_club_match_proposals_check2 check (minimum_team_size between 1 and team_size);

create or replace function public.arena_propose_club_match_v2(p_challenger uuid, p_opponent uuid, p_title text, p_format text, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_aggregation text, p_metric text, p_team_size integer, p_exercise uuid)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_aggregation is null or p_aggregation not in ('average','total','best')
 or p_metric is null or p_metric not in ('time','repetitions','distance','weight')
 or p_team_size is null or p_team_size not between 1 and 20
 or (p_exercise is not null and not exists(select 1 from public.exercise_catalog e where e.id=p_exercise and e.is_published))
 then raise exception 'Invalid team rules'; end if;
 v_id:=public.arena_propose_club_match(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at);
 update public.arena_club_match_proposals set aggregation=p_aggregation,metric=p_metric,team_size=p_team_size,exercise_id=p_exercise where id=v_id;
 return v_id;
end $function$;

create or replace function public.arena_propose_club_match_v3(p_challenger uuid, p_opponent uuid, p_title text, p_format text, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_aggregation text, p_metric text, p_team_size integer, p_exercise uuid, p_registration_deadline timestamp with time zone, p_lineup_deadline timestamp with time zone, p_selection_mode text, p_short_team_policy text, p_minimum_team_size integer)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_registration_deadline is null or p_registration_deadline<=now() or p_lineup_deadline is null
 or p_registration_deadline>=p_lineup_deadline or p_lineup_deadline>=p_starts_at
 or p_selection_mode is null or p_selection_mode not in ('manual','automatic')
 or p_short_team_policy is null or p_short_team_policy not in ('cancel','normal','handicap')
 or p_minimum_team_size is null or p_minimum_team_size not between least(2,p_team_size) and p_team_size
 or (p_short_team_policy='cancel' and p_minimum_team_size<>p_team_size)
 then raise exception 'Invalid match schedule'; end if;
 v_id:=public.arena_propose_club_match_v2(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 p_aggregation,p_metric,p_team_size,p_exercise);
 -- League/cup remain proposal-only; only single team fixtures use the start worker.
 update public.arena_club_match_proposals set registration_deadline=p_registration_deadline,lineup_deadline=p_lineup_deadline,
 selection_mode=p_selection_mode,short_team_policy=p_short_team_policy,minimum_team_size=p_minimum_team_size,
 schedule_state=case when p_format='team' then 'registration' else 'planning' end where id=v_id;
 return v_id;
end $function$;

create or replace function public.arena_propose_club_match_v4(p_challenger uuid, p_opponent uuid, p_title text, p_format text, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_aggregation text, p_metric text, p_team_size integer, p_exercise uuid, p_registration_deadline timestamp with time zone, p_lineup_deadline timestamp with time zone, p_selection_mode text, p_short_team_policy text, p_minimum_team_size integer, p_yellow_cards boolean, p_captain_double boolean)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_aggregation is null or p_aggregation not in ('average','total','best','points')
 or p_yellow_cards is null or p_captain_double is null
 or (p_aggregation<>'points' and (p_yellow_cards or p_captain_double))
 then raise exception 'Invalid points rules'; end if;
 if p_aggregation<>'points' and p_team_size<2 then raise exception 'A team needs at least two athletes'; end if;
 v_id:=public.arena_propose_club_match_v3(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 case when p_aggregation='points' then 'average' else p_aggregation end,p_metric,p_team_size,p_exercise,
 p_registration_deadline,p_lineup_deadline,p_selection_mode,p_short_team_policy,p_minimum_team_size);
 update public.arena_club_match_proposals set aggregation=p_aggregation,yellow_cards=p_yellow_cards,captain_double=p_captain_double where id=v_id;
 return v_id;
end $function$;
