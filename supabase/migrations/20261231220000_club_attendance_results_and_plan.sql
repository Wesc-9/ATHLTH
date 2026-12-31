-- Who came to a club session, what was trained there, and the plan the club
-- follows. A device position is never sent here: only that it was near.

create table if not exists public.community_group_event_attendance (
  event_id uuid not null references public.community_group_events(id) on delete cascade,
  -- A weekly session is one event, so the day tells which one it was (UTC).
  held_on date not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  group_id uuid not null references public.community_groups(id) on delete cascade,
  source text not null check (source in ('self', 'coach')),
  near_meeting_point boolean not null default false,
  marked_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (event_id, held_on, user_id)
);
create index if not exists community_group_event_attendance_group_idx
  on public.community_group_event_attendance(group_id, held_on desc);
create index if not exists community_group_event_attendance_user_idx
  on public.community_group_event_attendance(user_id);
create index if not exists community_group_event_attendance_marked_idx
  on public.community_group_event_attendance(marked_by);
alter table public.community_group_event_attendance enable row level security;
revoke all on public.community_group_event_attendance from anon, authenticated;
grant select on public.community_group_event_attendance to authenticated;
drop policy if exists club_attendance_read on public.community_group_event_attendance;
create policy club_attendance_read on public.community_group_event_attendance
  for select to authenticated
  using (private.is_community_group_member(group_id, (select auth.uid())));

-- The start of the session closest to a time, or null when there is none.
create or replace function private.club_session_start(
  p_starts timestamptz, p_repeat text, p_until timestamptz, p_at timestamptz)
returns timestamptz language plpgsql immutable set search_path = '' as $$
declare v_index integer := 0; v_start timestamptz;
begin
  if p_starts is null or p_at is null then return null; end if;
  if p_repeat = 'weekly' then
    v_index := round(extract(epoch from (p_at - p_starts)) / 604800)::integer;
    if v_index < 0 then return null; end if;
  end if;
  v_start := p_starts + make_interval(secs => v_index * 604800.0);
  if abs(extract(epoch from (p_at - v_start))) > 7200 then return null; end if;
  if v_index > 0 and p_until is not null and v_start > p_until + interval '1 day' then return null; end if;
  return v_start;
end $$;
revoke all on function private.club_session_start(timestamptz, text, timestamptz, timestamptz)
  from public, anon, authenticated;

create or replace function private.can_mark_club_attendance(p_event uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists (
    select 1 from public.community_group_events e
    where e.id = p_event
      and private.is_community_group_member(e.group_id, auth.uid())
      and (e.creator_id = auth.uid()
        or coalesce(private.can_start_club_competition(e.group_id), false)
        or exists (select 1 from public.community_group_content_hosts h
                   where h.content_type = 'event' and h.content_id = e.id and h.user_id = auth.uid())));
$$;
revoke all on function private.can_mark_club_attendance(uuid) from public, anon, authenticated;

create or replace function public.club_session_check_in(p_event uuid, p_at timestamptz, p_near boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare ev public.community_group_events%rowtype; v_start timestamptz; v_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select * into ev from public.community_group_events e where e.id = p_event;
  if ev.id is null or not private.is_community_group_member(ev.group_id, auth.uid()) then
    raise exception 'Session unavailable';
  end if;
  v_start := private.club_session_start(ev.starts_at, ev.repeat_rule, ev.repeat_until, p_at);
  if v_start is null or ev.status in ('draft', 'cancelled') then raise exception 'Session unavailable'; end if;
  v_end := v_start + greatest(coalesce(ev.ends_at - ev.starts_at, interval '1 hour'), interval '1 minute');
  if now() < v_start - interval '1 hour' or now() > v_end + interval '1 hour' then
    raise exception 'Check-in is closed';
  end if;
  if ev.meeting_lat is not null and ev.meeting_long is not null and not coalesce(p_near, false) then
    raise exception 'Not at the meeting point';
  end if;
  insert into public.community_group_event_attendance(
    event_id, held_on, user_id, group_id, source, near_meeting_point, marked_by)
  values (ev.id, (v_start at time zone 'UTC')::date, auth.uid(), ev.group_id, 'self',
          coalesce(p_near, false) and ev.meeting_lat is not null, auth.uid())
  on conflict (event_id, held_on, user_id) do nothing;
end $$;
revoke all on function public.club_session_check_in(uuid, timestamptz, boolean) from public, anon;
grant execute on function public.club_session_check_in(uuid, timestamptz, boolean) to authenticated;

-- Takes back what the member did. What a coach has ticked stays.
create or replace function public.club_session_check_out(p_event uuid, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare ev public.community_group_events%rowtype; v_start timestamptz;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select * into ev from public.community_group_events e where e.id = p_event;
  v_start := private.club_session_start(ev.starts_at, ev.repeat_rule, ev.repeat_until, p_at);
  if v_start is null then raise exception 'Session unavailable'; end if;
  delete from public.community_group_event_attendance a
  where a.event_id = p_event and a.held_on = (v_start at time zone 'UTC')::date
    and a.user_id = auth.uid() and a.source = 'self';
end $$;
revoke all on function public.club_session_check_out(uuid, timestamptz) from public, anon;
grant execute on function public.club_session_check_out(uuid, timestamptz) to authenticated;

create or replace function public.club_session_mark(
  p_event uuid, p_at timestamptz, p_users uuid[], p_here boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare ev public.community_group_events%rowtype; v_start timestamptz; v_day date;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not coalesce(private.can_mark_club_attendance(p_event), false) then
    raise exception 'Only coaches and organisers can tick attendance';
  end if;
  select * into ev from public.community_group_events e where e.id = p_event;
  v_start := private.club_session_start(ev.starts_at, ev.repeat_rule, ev.repeat_until, p_at);
  if v_start is null or ev.status in ('draft', 'cancelled') then raise exception 'Session unavailable'; end if;
  if now() < v_start - interval '1 hour' or now() > v_start + interval '14 days' then
    raise exception 'Attendance is closed';
  end if;
  if p_here is null or coalesce(cardinality(p_users), 0) not between 1 and 500 then
    raise exception 'Invalid choice';
  end if;
  v_day := (v_start at time zone 'UTC')::date;
  if p_here then
    insert into public.community_group_event_attendance(event_id, held_on, user_id, group_id, source, marked_by)
    select ev.id, v_day, m.user_id, ev.group_id, 'coach', auth.uid()
    from public.community_group_members m
    where m.group_id = ev.group_id and m.user_id = any(p_users)
    on conflict (event_id, held_on, user_id) do nothing;
  else
    delete from public.community_group_event_attendance a
    where a.event_id = ev.id and a.held_on = v_day and a.user_id = any(p_users);
  end if;
end $$;
revoke all on function public.club_session_mark(uuid, timestamptz, uuid[], boolean) from public, anon;
grant execute on function public.club_session_mark(uuid, timestamptz, uuid[], boolean) to authenticated;

-- What those who came trained. By name only for the caller and for members who
-- share their results with the club. The others count in the totals only when
-- they are at least three, so that nobody can be worked out.
create or replace function public.club_session_results(p_event uuid, p_at timestamptz)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare ev public.community_group_events%rowtype; v_start timestamptz; v_end timestamptz; result jsonb;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select * into ev from public.community_group_events e where e.id = p_event;
  if ev.id is null or not private.is_community_group_member(ev.group_id, auth.uid()) then
    raise exception 'Session unavailable';
  end if;
  v_start := private.club_session_start(ev.starts_at, ev.repeat_rule, ev.repeat_until, p_at);
  if v_start is null or ev.status in ('draft', 'cancelled') then raise exception 'Session unavailable'; end if;
  v_end := v_start + greatest(coalesce(ev.ends_at - ev.starts_at, interval '1 hour'), interval '1 minute');

  with done as (
    select w.user_id, (m.shares_records or w.user_id = auth.uid()) as open,
           sum(w.duration_seconds) as seconds, sum(w.distance_meters) as meters, sum(w.volume_kg) as kilograms
    from public.community_group_event_attendance a
    join public.community_group_members m on m.group_id = a.group_id and m.user_id = a.user_id
    join public.community_group_member_workouts w on w.group_id = a.group_id and w.user_id = a.user_id
    where a.event_id = ev.id and a.held_on = (v_start at time zone 'UTC')::date
      and w.completed_at > v_start and w.completed_at <= v_end + interval '2 hours'
      and w.completed_at - make_interval(secs => coalesce(w.duration_seconds, 0)) >= v_start - interval '1 hour'
      and (ev.activity_type not in ('running', 'walking', 'cycling', 'strength') or w.activity = ev.activity_type)
    group by 1, 2
  ), counted as (
    select d.* from done d
    where d.open or (select count(*) from done x where not x.open) >= 3
  )
  select jsonb_build_object(
    'people', (select count(*) from counted),
    'seconds', (select coalesce(sum(c.seconds), 0) from counted c),
    'meters', (select coalesce(sum(c.meters), 0) from counted c),
    'kilograms', (select coalesce(sum(c.kilograms), 0) from counted c),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object(
        'user_id', d.user_id, 'seconds', d.seconds, 'meters', d.meters, 'kilograms', d.kilograms)
        order by d.user_id), '[]'::jsonb) from done d where d.open))
  into result;
  return result;
end $$;
revoke all on function public.club_session_results(uuid, timestamptz) from public, anon;
grant execute on function public.club_session_results(uuid, timestamptz) to authenticated;

-- ------------------------------------------------- the plan the club follows
create table if not exists public.community_group_training_plans (
  group_id uuid primary key references public.community_groups(id) on delete cascade,
  item_id uuid not null references public.community_group_library_items(id) on delete cascade,
  starts_on date not null,
  weeks integer not null check (weeks between 1 and 52),
  set_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);
create index if not exists community_group_training_plans_item_idx on public.community_group_training_plans(item_id);
create index if not exists community_group_training_plans_set_by_idx on public.community_group_training_plans(set_by);
alter table public.community_group_training_plans enable row level security;
revoke all on public.community_group_training_plans from anon, authenticated;
grant select on public.community_group_training_plans to authenticated;
drop policy if exists club_training_plan_read on public.community_group_training_plans;
create policy club_training_plan_read on public.community_group_training_plans
  for select to authenticated
  using (private.is_community_group_member(group_id, (select auth.uid())));

-- No item ends the plan for the club. Copies in the calendars of members stay.
create or replace function public.set_club_training_plan(
  p_club uuid, p_item uuid default null, p_starts_on date default null, p_weeks integer default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not coalesce(private.can_start_club_competition(p_club), false) then
    raise exception 'Only owners, admins and coaches choose the plan';
  end if;
  if p_item is null then
    delete from public.community_group_training_plans t where t.group_id = p_club;
    return;
  end if;
  if p_starts_on is null or p_weeks is null or p_weeks not between 1 and 52
     or p_starts_on not between current_date - 370 and current_date + 370 then
    raise exception 'Invalid choice';
  end if;
  if not exists (select 1 from public.community_group_library_items i
                 where i.id = p_item and i.group_id = p_club and i.kind = 'plan') then
    raise exception 'The plan is not in the club library';
  end if;
  insert into public.community_group_training_plans(group_id, item_id, starts_on, weeks, set_by)
  values (p_club, p_item, date_trunc('week', p_starts_on::timestamp)::date, p_weeks, auth.uid())
  on conflict (group_id) do update set item_id = excluded.item_id, starts_on = excluded.starts_on,
    weeks = excluded.weeks, set_by = excluded.set_by, updated_at = now();
end $$;
revoke all on function public.set_club_training_plan(uuid, uuid, date, integer) from public, anon;
grant execute on function public.set_club_training_plan(uuid, uuid, date, integer) to authenticated;
