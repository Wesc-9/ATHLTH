create or replace function public.explore_route_preview(p_route_id uuid, p_source text)
returns jsonb
language sql stable security invoker set search_path = ''
as $$
with raw as (
  select v.id, v.user_id, v.activity_type, v.direction, v.duration_seconds, v.started_at,
    v.route_match_percent, to_jsonb(v) as payload, true as ranking_enabled
  from public.route_attempt_leaderboard v
  where p_source = 'community' and v.route_id = p_route_id and (select auth.uid()) is not null
  union all
  select v.id, v.user_id, v.activity_type, v.direction, v.duration_seconds, v.started_at,
    v.route_match_percent, (to_jsonb(v) - 'trail_id') || jsonb_build_object('route_id', v.trail_id),
    r.leaderboard_enabled
  from public.public_trail_attempt_leaderboard v
  join public.public_trails r on r.id = v.trail_id
  where p_source = 'trail' and v.trail_id = p_route_id and (select auth.uid()) is not null
), eligible as (
  select *, row_number() over (
    partition by activity_type, direction, user_id order by duration_seconds, started_at, id
  ) as athlete_attempt
  from raw where route_match_percent >= 85 and duration_seconds > 0
    and duration_seconds < 'Infinity'::float8
    and activity_type in ('running','walking') and direction in ('forward','reverse')
), ranked as (
  select *, row_number() over (
    partition by activity_type, direction order by duration_seconds, started_at, id
  ) as position
  from eligible where athlete_attempt = 1 and ranking_enabled
), groups as (
  select distinct activity_type, direction from eligible
)
select jsonb_build_object(
  'total_count', (select count(*) from raw),
  'groups', coalesce((
    select jsonb_object_agg(g.activity_type || ':' || g.direction, jsonb_build_object(
      'overall', coalesce((select jsonb_agg(r.payload order by r.position)
        from ranked r where r.activity_type=g.activity_type and r.direction=g.direction and r.position<=3), '[]'::jsonb),
      'personal', coalesce((select jsonb_agg(e.payload order by e.athlete_attempt)
        from eligible e where e.activity_type=g.activity_type and e.direction=g.direction
        and e.user_id=(select auth.uid()) and e.athlete_attempt<=3), '[]'::jsonb),
      'rank', (select r.position from ranked r where r.activity_type=g.activity_type
        and r.direction=g.direction and r.user_id=(select auth.uid()))
    )) from groups g
  ), '{}'::jsonb)
);
$$;
revoke execute on function public.explore_route_preview(uuid,text) from public, anon;
grant execute on function public.explore_route_preview(uuid,text) to authenticated;
