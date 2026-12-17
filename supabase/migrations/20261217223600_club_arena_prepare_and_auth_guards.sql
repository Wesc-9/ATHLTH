-- Explicit authentication at each exposed privilege boundary (defense in depth).
create or replace function public.arena_propose_club_match_v2(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_aggregation is null or p_aggregation not in ('average','total','best')
 or p_metric is null or p_metric not in ('time','repetitions','distance','weight')
 or p_team_size is null or p_team_size not between 2 and 20
 or (p_exercise is not null and not exists(select 1 from public.exercise_catalog e where e.id=p_exercise and e.is_published))
 then raise exception 'Invalid team rules'; end if;
 v_id:=public.arena_propose_club_match(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at);
 update public.arena_club_match_proposals set aggregation=p_aggregation,metric=p_metric,team_size=p_team_size,exercise_id=p_exercise where id=v_id;
 return v_id;
end $$;

create or replace function public.arena_set_club_roster(p_match uuid,p_club uuid,p_users uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id) or not private.arena_club_can_select(p_club,v.exercise_id)
 or exists(select 1 from public.arena_club_match_locks l where l.match_id=p_match and l.club_id=p_club)
 or p_users is null or coalesce(array_ndims(p_users),1)<>1 or cardinality(p_users)>v.team_size
 or (select count(distinct u) from unnest(p_users) u)<>(select count(u) from unnest(p_users) u)
 or exists(select 1 from unnest(p_users) u where u is not null and not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=u))
 or exists(select 1 from public.arena_club_match_roster r where r.match_id=p_match and r.club_id<>p_club and r.user_id=any(p_users))
 then raise exception 'Invalid or locked roster'; end if;
 delete from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club
 and not exists(select 1 from unnest(p_users) u where u=r.user_id);
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot)
 select p_match,p_club,u,position::integer from unnest(p_users) with ordinality as s(u,position) where u is not null
 on conflict(match_id,user_id) do update set slot=excluded.slot;
end $$;

create or replace function public.arena_set_club_reserves(p_match uuid,p_club uuid,p_users uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id) or not private.arena_club_can_select(p_club,v.exercise_id)
 or exists(select 1 from public.arena_club_match_locks l where l.match_id=p_match and l.club_id=p_club)
 or p_users is null or cardinality(p_users)>v.team_size
 or (select count(distinct u) from unnest(p_users) u)<>cardinality(p_users)
 or exists(select 1 from unnest(p_users) u where not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=u))
 then raise exception 'Invalid reserve list'; end if;
 delete from public.arena_club_reserve_candidates r where r.match_id=p_match and r.club_id=p_club;
 insert into public.arena_club_reserve_candidates(match_id,club_id,user_id)
 select p_match,p_club,u from unnest(p_users) u;
end $$;

create or replace function public.arena_previous_club_lineup(p_match uuid,p_club uuid)
returns table(user_id uuid,slot integer)
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; previous uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or v.status<>'accepted' or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id) then raise exception 'Not authorized'; end if;
 select p.id into previous from public.arena_club_match_proposals p
 join public.arena_club_match_locks l on l.match_id=p.id and l.club_id=p_club
 where p.id<>p_match and p.status='accepted' and p.starts_at<v.starts_at
 and p.exercise_id is not distinct from v.exercise_id and p.metric=v.metric
 order by p.starts_at desc limit 1;
 return query select r.user_id,r.slot from public.arena_club_match_roster r
 where r.match_id=previous and r.club_id=p_club and r.response='accepted'
 and exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=r.user_id)
 and not exists(select 1 from public.arena_club_match_roster o where o.match_id=p_match and o.club_id<>p_club and o.user_id=r.user_id)
 order by r.slot limit v.team_size;
end $$;

create or replace function public.arena_suggest_club_lineup(p_match uuid,p_club uuid)
returns table(user_id uuid,slot integer)
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id)
 then raise exception 'Not authorized'; end if;
 return query with eligible as (
  select a.user_id,a.created_at,
  (select count(*) from public.arena_club_match_roster r
    join public.arena_club_match_proposals p on p.id=r.match_id
    join public.arena_club_match_locks l on l.match_id=r.match_id and l.club_id=r.club_id
    where r.user_id=a.user_id and r.club_id=p_club and r.response='accepted'
    and p.status='accepted' and p.starts_at<v.starts_at
    and p.exercise_id is not distinct from v.exercise_id and p.metric=v.metric
    and p.starts_at>=v.starts_at-interval '180 days') continuity
  from public.arena_club_match_availability a
  where a.match_id=p_match and a.club_id=p_club
  and exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=a.user_id)
  and not exists(select 1 from public.arena_club_match_roster r where r.match_id=p_match and r.user_id=a.user_id
   and (r.club_id<>p_club or r.response='declined'))
 ), ordered as (
  select e.user_id,row_number() over(order by e.continuity desc,e.created_at,e.user_id)::integer position
  from eligible e
 )
 select o.user_id,o.position from ordered o where o.position<=v.team_size order by o.position;
end $$;

create or replace function public.arena_propose_club_match_v3(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_registration_deadline is null or p_registration_deadline<=now() or p_lineup_deadline is null
 or p_registration_deadline>=p_lineup_deadline or p_lineup_deadline>=p_starts_at
 or p_selection_mode is null or p_selection_mode not in ('manual','automatic')
 or p_short_team_policy is null or p_short_team_policy not in ('cancel','normal','handicap')
 or p_minimum_team_size is null or p_minimum_team_size not between 2 and p_team_size
 or (p_short_team_policy='cancel' and p_minimum_team_size<>p_team_size)
 then raise exception 'Invalid match schedule'; end if;
 v_id:=public.arena_propose_club_match_v2(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 p_aggregation,p_metric,p_team_size,p_exercise);
 -- League/cup remain proposal-only; only single team fixtures use the start worker.
 update public.arena_club_match_proposals set registration_deadline=p_registration_deadline,lineup_deadline=p_lineup_deadline,
 selection_mode=p_selection_mode,short_team_policy=p_short_team_policy,minimum_team_size=p_minimum_team_size,
 schedule_state=case when p_format='team' then 'registration' else 'planning' end where id=v_id;
 return v_id;
end $$;

create or replace function public.arena_lock_club_roster(p_match uuid,p_club uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; n integer;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or v.schedule_state='cancelled' or now()>=coalesce(v.lineup_deadline,v.starts_at)
 or (v.selection_mode='automatic' and now()<v.registration_deadline)
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id) then raise exception 'Cannot lock roster'; end if;
 select count(*) into n from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club and r.response='accepted'
 and exists(select 1 from public.community_group_members m where m.group_id=r.club_id and m.user_id=r.user_id);
 if n<coalesce(v.minimum_team_size,v.team_size) or n>v.team_size or n<>(select count(*) from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club)
 then raise exception 'All selected athletes must consent and minimum team size must be met'; end if;
 insert into public.arena_club_match_locks(match_id,club_id) values(p_match,p_club) on conflict do nothing;
end $$;

create or replace function public.arena_propose_club_match_v4(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer,
 p_yellow_cards boolean,p_captain_double boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_aggregation is null or p_aggregation not in ('average','total','best','points')
 or p_yellow_cards is null or p_captain_double is null
 or (p_aggregation<>'points' and (p_yellow_cards or p_captain_double))
 then raise exception 'Invalid points rules'; end if;
 v_id:=public.arena_propose_club_match_v3(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 case when p_aggregation='points' then 'average' else p_aggregation end,p_metric,p_team_size,p_exercise,
 p_registration_deadline,p_lineup_deadline,p_selection_mode,p_short_team_policy,p_minimum_team_size);
 update public.arena_club_match_proposals set aggregation=p_aggregation,yellow_cards=p_yellow_cards,captain_double=p_captain_double where id=v_id;
 return v_id;
end $$;

create or replace function public.arena_propose_club_match_v5(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer,
 p_yellow_cards boolean,p_captain_double boolean,p_absence_percent integer,p_mvp_points integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_absence_percent is null or p_absence_percent not between 0 and 25 or p_mvp_points is null or p_mvp_points not between 0 and 3
 or p_aggregation is null or (p_aggregation='points' and p_absence_percent<>0)
 or (p_aggregation<>'points' and p_mvp_points<>0) then raise exception 'Invalid adjustment rules'; end if;
 v_id:=public.arena_propose_club_match_v4(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 p_aggregation,p_metric,p_team_size,p_exercise,p_registration_deadline,p_lineup_deadline,p_selection_mode,
 p_short_team_policy,p_minimum_team_size,p_yellow_cards,p_captain_double);
 update public.arena_club_match_proposals set absence_percent=p_absence_percent,mvp_points=p_mvp_points,
 yellow_cards=case when p_aggregation='points' then p_yellow_cards else p_absence_percent>0 end where id=v_id;
 return v_id;
end $$;

-- One-step Arena creation for an unambiguous catalogue repetition exercise.
-- The existing Arena creator remains authoritative for invitation privacy,
-- blocks, publication validation and rate limits. No impersonated JWT.
create function public.arena_prepare_club_event(p_match uuid,p_club uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; t public.athlth_tournaments%rowtype;
 actor uuid:=auth.uid(); event_id uuid; d record; invited uuid[]; all_players uuid[]; hours integer;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or v.schedule_state='cancelled' or v.format<>'team'
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not coalesce(private.can_manage_community_group(p_club),false)
 or v.starts_at<=now() or v.registration_deadline is null
 or (select count(*) from public.arena_club_match_locks k where k.match_id=v.id)<>2
 or exists(select 1 from public.arena_club_event_links l where l.match_id=v.id)
 then raise exception 'Both teams must be locked and the exercise unstarted'; end if;
 if v.metric<>'repetitions' or v.exercise_id is null or not exists(
   select 1 from public.exercise_catalog e where e.id=v.exercise_id and e.is_published
   and e.category in ('strength','core','strength-endurance','carry','conditioning')
   and not e.competition_hold_only)
 then raise exception 'Use explicit Arena measurement setup for this exercise'; end if;
 select array_agg(r.user_id order by r.club_id,r.slot) into all_players
 from public.arena_club_match_roster r where r.match_id=v.id and r.response='accepted';
 if all_players is null or cardinality(all_players)<4
 or exists(select 1 from unnest(all_players) u where not exists(
   select 1 from private.arena_club_representation a join public.arena_club_match_roster r
   on r.match_id=v.id and r.user_id=a.user_id and r.club_id=a.club_id
   where a.scope_id=coalesce(v.series_id,v.id) and a.user_id=u))
 then raise exception 'Confirmed club representation required'; end if;
 invited:=array(select u from unnest(all_players) u where u<>actor);
 hours:=greatest(1,least(672,ceil(extract(epoch from (v.ends_at-v.starts_at))/3600)::integer));
 event_id:=public.athlth_tournament_create_competition(
 v.title,'league',null,null,4,2,invited,array[]::text[],'owner',1,null,null,false,
 array['strength']::text[],'owner',7,hours,'all',array[]::integer[],'opponent',false,false,3,1,
 jsonb_build_object('singleEventMode',true,'startMode','scheduled','startsAt',v.starts_at,
 'invitationDays',greatest(1,least(30,ceil(extract(epoch from(v.starts_at-now()))/86400)::integer)),
 'unansweredPolicy','cancel','invitationPermission','admin','joinApproval','admin','allowFeedPost',false,
 'unlock','interval','unit','day','every',1,'environment','any','selectedExerciseIDs',jsonb_build_array(v.exercise_id),
 'raceRules',jsonb_build_object('discipline','workout','recordingDevice','any','exerciseScoringVersion',2,
 'competitionEndsAt',v.ends_at,'countdownSeconds',10)));
 -- Non-playing organizers are not athletes. Remove only the automatically
 -- created owner entry of this brand-new event, before exposing it.
 if not actor=any(all_players) then
  delete from public.athlth_tournament_entries e where e.tournament_id=event_id and e.user_id=actor;
 end if;
 if exists(select e.user_id from public.athlth_tournament_entries e where e.tournament_id=event_id
  except select unnest(all_players)) or exists(select unnest(all_players)
  except select e.user_id from public.athlth_tournament_entries e where e.tournament_id=event_id)
 then raise exception 'Arena roster does not match club agreement'; end if;
 select * into t from public.athlth_tournaments where id=event_id;
 if (select count(*) from private.athlth_single_event_exercise_definitions(event_id))<>1 then raise exception 'Invalid Arena exercise'; end if;
 select x.* into d from private.athlth_single_event_exercise_definitions(event_id) x;
 if d.metric<>'repetitions' then raise exception 'Measurement mismatch'; end if;
 -- Pending link is saved now, so athletes can open the lobby and consent.
 -- Existing opponent approval validates the exact accepted entrants and
 -- readiness is still checked by the scheduled Arena starter.
 insert into public.arena_club_event_links(match_id,tournament_id,candidate_id,event_title,definition,rules,rule_version,proposed_by_club)
 values(v.id,event_id,d.candidate_id,t.title,to_jsonb(d),t.race_rules,t.rule_version,p_club);
 return event_id;
end $$;
revoke all on function public.arena_prepare_club_event(uuid,uuid) from public,anon,authenticated;
grant execute on function public.arena_prepare_club_event(uuid,uuid) to authenticated;
