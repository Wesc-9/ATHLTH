-- Review migration: member-only availability aggregates and existing
-- recorded club activity. No new HealthKit data or private workout metrics.
begin;

create table if not exists public.community_group_availability (
  group_id uuid not null references public.community_groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  weekdays smallint[] not null default '{}',
  updated_at timestamptz not null default now(),
  primary key (group_id, user_id),
  check (cardinality(weekdays) <= 7 and array_position(weekdays, null) is null
    and weekdays <@ array[1,2,3,4,5,6,7]::smallint[])
);
alter table public.community_group_availability enable row level security;
-- Access exclusively through scoped RPCs; no raw member availability list.
revoke all on public.community_group_availability from public, anon, authenticated;

create or replace function public.set_community_group_availability(
  p_group_id uuid, p_days integer[]
) returns void
language plpgsql security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  normalized smallint[];
begin
  if actor is null or not (
    coalesce(private.is_community_group_member(p_group_id, actor), false) or exists (
      select 1 from public.community_groups g where g.id = p_group_id and g.creator_id = actor
    )
  ) then raise exception 'Group membership required' using errcode = '42501'; end if;
  if p_days is null or cardinality(p_days) > 7 or array_position(p_days, null) is not null
     or not (p_days <@ array[1,2,3,4,5,6,7]) then
    raise exception 'Invalid weekdays' using errcode = '22023';
  end if;
  select coalesce(array_agg(distinct d::smallint order by d::smallint), '{}') into normalized
    from unnest(p_days) as x(d);
  if cardinality(normalized) = 0 then
    delete from public.community_group_availability a where a.group_id = p_group_id and a.user_id = actor;
  else
    insert into public.community_group_availability(group_id,user_id,weekdays)
      values(p_group_id, actor, normalized)
      on conflict(group_id,user_id) do update set weekdays = excluded.weekdays, updated_at = now();
  end if;
end;
$$;

create or replace function public.get_community_group_planning_summary(p_group_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  as_of timestamptz := now();
  recent timestamptz := as_of - interval '30 days';
  previous timestamptz := as_of - interval '60 days';
  result jsonb;
begin
  if actor is null or not (
    coalesce(private.is_community_group_member(p_group_id, actor), false) or exists (
      select 1 from public.community_groups g where g.id = p_group_id and g.creator_id = actor
    )
  ) then raise exception 'Group membership required' using errcode = '42501'; end if;

  with members as (
    select gm.user_id from public.community_group_members gm where gm.group_id = p_group_id
    union select g.creator_id from public.community_groups g where g.id = p_group_id
  ),
  availability as (
    select a.user_id, a.weekdays from public.community_group_availability a
    join members m on m.user_id = a.user_id where a.group_id = p_group_id
  ),
  counts as (
    select d.day, count(a.user_id)::integer as n
    from generate_series(1,7) d(day)
    left join availability a on d.day = any(a.weekdays)
    group by d.day
  ),
  workout_rows as (
    select w.user_id, w.workout_id, w.completed_at from public.community_group_member_workouts w
    join members m on m.user_id = w.user_id
    where w.group_id = p_group_id and w.completed_at >= previous and w.completed_at <= as_of
    union all
    select cw.user_id, cw.workout_id, cw.created_at from public.community_group_challenge_workouts cw
    join public.community_group_challenges c on c.id = cw.challenge_id
    join members m on m.user_id = cw.user_id
    where c.group_id = p_group_id and cw.created_at >= previous and cw.created_at <= as_of
      and cw.verification_status <> 'unverified' and not cw.is_manual and c.status <> 'cancelled'
  ),
  workouts as (
    select user_id, workout_id, min(completed_at) as completed_at
      from workout_rows group by user_id, workout_id
  ),
  workout_counts as (
    select count(*) filter (where completed_at >= recent) as current_workouts,
      count(*) filter (where completed_at < recent) as previous_workouts,
      count(distinct user_id) filter (where completed_at >= recent) as active_members
      from workouts
  ),
  verified_contributions as (
    -- A workout may contribute to more than one club challenge. Count at
    -- most one contribution per workout and metric (never sum duplicates).
    select cw.user_id, cw.workout_id, c.metric,
      max(greatest(cw.contribution,0)) as contribution
    from public.community_group_challenge_workouts cw
    join public.community_group_challenges c on c.id = cw.challenge_id
    join members m on m.user_id = cw.user_id
    where c.group_id = p_group_id and c.metric in ('distance_km','active_minutes')
      and c.status <> 'cancelled' and cw.verification_status <> 'unverified'
      and not cw.is_manual and cw.created_at >= recent and cw.created_at <= as_of
    group by cw.user_id, cw.workout_id, c.metric
  ),
  contributions as (
    select coalesce(sum(contribution) filter (where metric = 'distance_km'),0) as distance_km,
           coalesce(sum(contribution) filter (where metric = 'active_minutes'),0) as minutes
    from verified_contributions
  ),
  events as (
    select count(*) as attendees
    from public.community_group_event_rsvps r
    join public.community_group_events e on e.id = r.event_id and e.group_id = p_group_id
    join members m on m.user_id = r.user_id
    where r.group_id = p_group_id and r.status = 'going'
      and e.status not in ('cancelled','draft') and e.starts_at >= recent and e.starts_at <= as_of
  )
  select jsonb_build_object(
    'own_days', coalesce((select to_jsonb(a.weekdays) from availability a where a.user_id = actor), '[]'::jsonb),
    'day_counts', (select jsonb_agg(n order by day) from counts),
    'current_workouts', w.current_workouts, 'previous_workouts', w.previous_workouts,
    'active_members', w.active_members, 'event_attendees', e.attendees,
    'challenge_distance_km', c.distance_km, 'challenge_minutes', c.minutes
  ) into result from workout_counts w cross join contributions c cross join events e;
  return result;
end;
$$;
revoke all on function public.set_community_group_availability(uuid,integer[]) from public, anon;
revoke all on function public.get_community_group_planning_summary(uuid) from public, anon;
grant execute on function public.set_community_group_availability(uuid,integer[]) to authenticated;
grant execute on function public.get_community_group_planning_summary(uuid) to authenticated;
commit;
