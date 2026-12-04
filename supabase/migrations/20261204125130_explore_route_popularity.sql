create or replace function public.explore_route_popularity(p_route_ids uuid[])
returns table(route_id uuid, total_attempts bigint, weekly_attempts bigint)
language sql stable security invoker set search_path = ''
as $$
  with requested as (
    select distinct unnest(p_route_ids) as id
    where cardinality(p_route_ids) between 1 and 100 and (select auth.uid()) is not null
  ), attempts as (
    select a.route_id, a.user_id, a.workout_id, a.started_at
    from public.route_attempts a
    join requested q on q.id = a.route_id
    join public.community_routes r on r.id = a.route_id and r.visibility = 'public'
    where a.route_match_percent >= 85 and a.direction in ('forward','reverse')
    union all
    select a.trail_id, a.user_id, a.workout_id, a.started_at
    from public.public_trail_attempts a
    join requested q on q.id = a.trail_id
    join public.public_trails r on r.id = a.trail_id and r.leaderboard_enabled
    where a.route_match_percent >= 85 and a.direction in ('forward','reverse')
  )
  select a.route_id, count(distinct (a.user_id,a.workout_id)),
    case when count(distinct a.user_id) filter (where a.started_at >= now() - interval '7 days') >= 3
      then count(distinct (a.user_id,a.workout_id)) filter (where a.started_at >= now() - interval '7 days')
      else 0 end
  from attempts a group by a.route_id
  having count(distinct a.user_id) >= 3;
$$;
revoke execute on function public.explore_route_popularity(uuid[]) from public, anon;
grant execute on function public.explore_route_popularity(uuid[]) to authenticated;
