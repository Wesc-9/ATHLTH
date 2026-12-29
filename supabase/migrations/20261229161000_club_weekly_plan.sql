-- A Club's weekly challenge can run by itself: a list of challenges, a weekday and a
-- time. The next one starts when it is due. Weekly challenges may also count one
-- activity only, and lifted kilos or repetitions.

-- Production has had these columns since September, but no migration ever added
-- them, so a database built from the repository could not save a club challenge.
alter table public.community_group_challenges add column if not exists activity_config jsonb;
alter table public.community_group_events add column if not exists activity_config jsonb;

create table if not exists public.community_club_weekly_plans (
  group_id uuid primary key references public.community_groups(id) on delete cascade,
  enabled boolean not null default true,
  weekday smallint not null check (weekday between 1 and 7),
  start_minute smallint not null check (start_minute between 0 and 1439),
  duration_days smallint not null check (duration_days between 1 and 7),
  repeats boolean not null default true,
  time_zone text not null default 'Europe/Oslo',
  items jsonb not null default '[]'::jsonb check (jsonb_typeof(items) = 'array'),
  next_index integer not null default 0 check (next_index >= 0),
  next_start_at timestamptz,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);

create index if not exists community_club_weekly_plans_due_idx
  on public.community_club_weekly_plans (next_start_at) where enabled;
create index if not exists community_club_weekly_plans_updated_by_idx
  on public.community_club_weekly_plans (updated_by);

alter table public.community_club_weekly_plans enable row level security;
revoke all on public.community_club_weekly_plans from public, anon, authenticated;
grant select on public.community_club_weekly_plans to authenticated;

drop policy if exists club_weekly_plans_select_members on public.community_club_weekly_plans;
create policy club_weekly_plans_select_members on public.community_club_weekly_plans
for select to authenticated
using (private.is_community_group_member(group_id, (select auth.uid())));

create or replace function private.is_club_publisher(p_group_id uuid, p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null and exists (
    select 1 from public.community_groups club
    left join public.community_group_members member
      on member.group_id = club.id and member.user_id = p_user_id
    where club.id = p_group_id
      and (club.creator_id = p_user_id or member.role in ('owner', 'admin', 'contributor')));
$function$;
revoke all on function private.is_club_publisher(uuid, uuid) from public, anon, authenticated;

-- The scheduler has no signed-in user. The row's own creator is checked instead;
-- a signed-in user can still only write as themselves.
create or replace function private.guard_group_challenge_kind()
returns trigger
language plpgsql
security definer
set search_path = 'pg_catalog', 'public', 'private'
as $function$
begin
  if tg_op = 'INSERT' then
    if new.challenge_kind = 'standard' then
      return new;
    end if;
  elsif new.challenge_kind is not distinct from old.challenge_kind then
    return new;
  end if;

  if not private.is_club_publisher(new.group_id, coalesce((select auth.uid()), new.creator_id)) then
    raise exception 'Only Club managers and contributors can change the weekly challenge type';
  end if;
  return new;
end;
$function$;

-- What is wrong with one weekly challenge, or null when it can be used.
create or replace function private.club_weekly_item_problem(p_item jsonb)
returns text
language plpgsql
immutable
set search_path = ''
as $function$
declare
  metric text := p_item->>'metric';
  activity text := p_item->>'activity';
  target double precision;
begin
  if jsonb_typeof(p_item) is distinct from 'object' then
    return 'Invalid weekly challenge';
  end if;
  if char_length(btrim(coalesce(p_item->>'title', ''))) not between 1 and 160
     or char_length(coalesce(p_item->>'summary', '')) > 800 then
    return 'Invalid weekly challenge title or description';
  end if;
  if coalesce(metric, '') not in
     ('workouts', 'distance_km', 'active_minutes', 'strength_volume_kg', 'strength_reps') then
    return 'Weekly Club challenges support workouts, distance, minutes, kilos or repetitions';
  end if;
  if activity is not null and activity not in ('running', 'walking', 'cycling', 'strength') then
    return 'Unknown activity';
  end if;
  if metric in ('strength_volume_kg', 'strength_reps') and activity is distinct from 'strength' then
    return 'Kilos and repetitions need strength workouts';
  end if;
  if metric = 'distance_km' and activity = 'strength' then
    return 'Strength workouts have no distance';
  end if;
  if jsonb_typeof(p_item->'target') is distinct from 'number' then
    return 'Weekly goal must be a finite positive value';
  end if;
  target := (p_item->>'target')::double precision;
  if target <= 0 or target > 100000000 then
    return 'Weekly goal must be a finite positive value';
  end if;
  return null;
end;
$function$;
revoke all on function private.club_weekly_item_problem(jsonb) from public, anon, authenticated;

create or replace function private.insert_club_weekly_challenge(
  p_id uuid, p_group_id uuid, p_creator uuid, p_item jsonb,
  p_starts_at timestamptz, p_ends_at timestamptz)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  activity text := p_item->>'activity';
begin
  insert into public.community_group_challenges (
    id, group_id, creator_id, title, summary, metric, target_value,
    starts_at, ends_at, image_url, activity_config, challenge_kind,
    status, organizer_kind, organizer_user_id, scoring_mode,
    attempt_limit, route_verification_enabled, route_tolerance_meters, join_required)
  values (
    p_id, p_group_id, p_creator, btrim(p_item->>'title'), coalesce(p_item->>'summary', ''),
    p_item->>'metric', (p_item->>'target')::double precision,
    p_starts_at, p_ends_at, nullif(p_item->>'image', ''),
    case when activity is not null then jsonb_build_object(
      'activity_type', activity,
      'mode', case when activity = 'strength' then 'strength' else 'free' end) end,
    'weekly', 'upcoming', 'group', null, 'cumulative', null, false, 100, true);

  insert into public.community_group_challenge_participants(group_id, challenge_id, user_id, status)
  values (p_group_id, p_id, p_creator, 'joined')
  on conflict (challenge_id, user_id) do update set status = 'joined';

  -- Never replaces a weekly challenge that is still running.
  update public.community_groups club
  set featured_challenge_id = p_id, updated_at = now()
  where club.id = p_group_id
    and not exists (
      select 1 from public.community_group_challenges current_one
      where current_one.id = club.featured_challenge_id
        and current_one.group_id = club.id
        and current_one.ends_at >= now()
        and current_one.status not in ('cancelled', 'draft'));
end;
$function$;
revoke all on function private.insert_club_weekly_challenge(uuid, uuid, uuid, jsonb, timestamptz, timestamptz)
  from public, anon, authenticated;

-- Same arguments as v1, which older app versions keep using.
create or replace function public.create_community_group_weekly_challenge_v2(
  p_id uuid,
  p_group_id uuid,
  p_title text,
  p_summary text,
  p_metric text,
  p_target_value double precision,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_image_url text,
  p_activity_config jsonb,
  p_options jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  actor uuid := (select auth.uid());
  item jsonb;
  problem text;
begin
  if not private.is_club_publisher(p_group_id, actor) then
    raise exception 'Only owners, admins and contributors can create weekly Club challenges';
  end if;
  if p_target_value is null or p_target_value in ('NaN', 'Infinity', '-Infinity') then
    raise exception 'Weekly goal must be a finite positive value';
  end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at <= p_starts_at
     or p_ends_at <= now() or p_ends_at > p_starts_at + interval '32 days' then
    raise exception 'Weekly challenge must end after it starts';
  end if;
  item := jsonb_strip_nulls(jsonb_build_object(
    'title', p_title, 'summary', p_summary, 'metric', p_metric, 'target', p_target_value,
    'image', p_image_url, 'activity', p_activity_config->>'activity_type'));
  problem := private.club_weekly_item_problem(item);
  if problem is not null then
    raise exception '%', problem;
  end if;
  perform private.insert_club_weekly_challenge(p_id, p_group_id, actor, item, p_starts_at, p_ends_at);
  return p_id;
end;
$function$;
revoke all on function public.create_community_group_weekly_challenge_v2(
  uuid, uuid, text, text, text, double precision, timestamptz, timestamptz, text, jsonb, jsonb)
  from public, anon;
grant execute on function public.create_community_group_weekly_challenge_v2(
  uuid, uuid, text, text, text, double precision, timestamptz, timestamptz, text, jsonb, jsonb)
  to authenticated;

-- First moment after p_after that is this weekday and time where the Club lives.
create or replace function private.next_club_week_start(
  p_after timestamptz, p_weekday integer, p_minute integer, p_zone text)
returns timestamptz
language plpgsql
stable
set search_path = ''
as $function$
declare
  local_now timestamp := p_after at time zone p_zone;
  day date := local_now::date + ((p_weekday - extract(isodow from local_now)::integer + 7) % 7);
  start_at timestamptz := (day + make_interval(mins => p_minute)) at time zone p_zone;
begin
  if start_at <= p_after then
    start_at := (day + 7 + make_interval(mins => p_minute)) at time zone p_zone;
  end if;
  return start_at;
end;
$function$;
revoke all on function private.next_club_week_start(timestamptz, integer, integer, text)
  from public, anon, authenticated;

-- Lasts to the end of the last day.
create or replace function private.club_week_end(p_start timestamptz, p_days integer, p_zone text)
returns timestamptz
language sql
stable
set search_path = ''
as $function$
  select (((p_start at time zone p_zone)::date + p_days)::timestamp at time zone p_zone) - interval '1 second';
$function$;
revoke all on function private.club_week_end(timestamptz, integer, text) from public, anon, authenticated;

create or replace function public.save_club_weekly_plan_v1(
  p_group_id uuid,
  p_enabled boolean,
  p_weekday integer,
  p_start_minute integer,
  p_duration_days integer,
  p_repeats boolean,
  p_time_zone text,
  p_items jsonb
)
returns public.community_club_weekly_plans
language plpgsql
security definer
set search_path = ''
as $function$
declare
  actor uuid := (select auth.uid());
  zone text := coalesce(nullif(btrim(p_time_zone), ''), 'Europe/Oslo');
  problem text;
  saved public.community_club_weekly_plans%rowtype;
begin
  if not private.is_club_publisher(p_group_id, actor) then
    raise exception 'Only owners, admins and contributors can plan weekly Club challenges';
  end if;
  if p_weekday is null or p_weekday not between 1 and 7
     or p_start_minute is null or p_start_minute not between 0 and 1439
     or p_duration_days is null or p_duration_days not between 1 and 7 then
    raise exception 'Invalid weekly schedule';
  end if;
  if not exists (select 1 from pg_catalog.pg_timezone_names known where known.name = zone) then
    raise exception 'Unknown time zone';
  end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) > 26 then
    raise exception 'A weekly plan has room for 26 challenges';
  end if;
  if coalesce(p_enabled, false) and jsonb_array_length(p_items) = 0 then
    raise exception 'Add at least one challenge to the weekly plan';
  end if;
  select private.club_weekly_item_problem(entry.value) into problem
  from jsonb_array_elements(p_items) entry
  where private.club_weekly_item_problem(entry.value) is not null limit 1;
  if problem is not null then
    raise exception '%', problem;
  end if;
  -- Nobody has looked at pictures in a plan, so only ATHLTH's own are allowed.
  if exists (select 1 from jsonb_array_elements(p_items) entry
             where coalesce(entry.value->>'image', '') <> ''
               and entry.value->>'image' !~ '^athlth-asset://[A-Za-z0-9]{1,60}$') then
    raise exception 'A weekly plan uses ATHLTH pictures';
  end if;

  insert into public.community_club_weekly_plans as plan (
    group_id, enabled, weekday, start_minute, duration_days, repeats, time_zone,
    items, next_index, next_start_at, updated_by, updated_at)
  values (
    p_group_id, coalesce(p_enabled, false), p_weekday, p_start_minute, p_duration_days,
    coalesce(p_repeats, true), zone,
    (select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'id', entry.value->>'id', 'suggestion', entry.value->>'suggestion',
        'title', btrim(entry.value->>'title'), 'summary', coalesce(entry.value->>'summary', ''),
        'metric', entry.value->>'metric', 'target', entry.value->'target',
        'activity', entry.value->>'activity', 'image', nullif(entry.value->>'image', '')))
        order by entry.ordinality), '[]'::jsonb)
     from jsonb_array_elements(p_items) with ordinality entry),
    0, private.next_club_week_start(now(), p_weekday, p_start_minute, zone), actor, now())
  on conflict (group_id) do update set
    enabled = excluded.enabled, weekday = excluded.weekday, start_minute = excluded.start_minute,
    duration_days = excluded.duration_days, repeats = excluded.repeats, time_zone = excluded.time_zone,
    items = excluded.items, next_index = 0, next_start_at = excluded.next_start_at,
    updated_by = excluded.updated_by, updated_at = excluded.updated_at
  returning * into saved;
  return saved;
end;
$function$;
revoke all on function public.save_club_weekly_plan_v1(
  uuid, boolean, integer, integer, integer, boolean, text, jsonb) from public, anon;
grant execute on function public.save_club_weekly_plan_v1(
  uuid, boolean, integer, integer, integer, boolean, text, jsonb) to authenticated;

create or replace function private.roll_club_weekly_plans()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  plan public.community_club_weekly_plans%rowtype;
  following timestamptz;
  finish timestamptz;
  item jsonb;
  publisher uuid;
  challenge uuid;
  position_now integer;
  amount integer;
  made integer := 0;
begin
  for plan in
    select * from public.community_club_weekly_plans due
    where due.enabled and due.next_start_at <= now()
    order by due.next_start_at limit 200
    for update skip locked
  loop
    begin
      amount := jsonb_array_length(plan.items);
      following := private.next_club_week_start(
        greatest(now(), plan.next_start_at), plan.weekday, plan.start_minute, plan.time_zone);
      finish := private.club_week_end(plan.next_start_at, plan.duration_days, plan.time_zone);
      position_now := case when plan.next_index < amount then plan.next_index else 0 end;

      if amount = 0 then
        update public.community_club_weekly_plans set enabled = false where group_id = plan.group_id;
        continue;
      end if;
      -- A weekly challenge made by hand has the week, and a start missed by more
      -- than a day is not made up for. The same challenge then waits a week.
      if plan.next_start_at < now() - interval '1 day' or finish <= now() or exists (
        select 1 from public.community_group_challenges other
        where other.group_id = plan.group_id and other.challenge_kind = 'weekly'
          and other.status not in ('cancelled', 'draft')
          and other.starts_at < finish and other.ends_at > plan.next_start_at
      ) then
        update public.community_club_weekly_plans set next_start_at = following
        where group_id = plan.group_id;
        continue;
      end if;

      item := plan.items->position_now;
      if private.is_club_publisher(plan.group_id, plan.updated_by) then
        publisher := plan.updated_by;
      else
        select club.creator_id into publisher from public.community_groups club where club.id = plan.group_id;
      end if;

      challenge := gen_random_uuid();
      perform private.insert_club_weekly_challenge(
        challenge, plan.group_id, publisher, item, plan.next_start_at, finish);
      -- Everyone else is told by the challenge's own notice.
      insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id, group_id)
      select publisher, 'group_challenge', 'New challenge in ' || club.name, btrim(item->>'title'),
        'community_group_challenge', challenge, plan.group_id
      from public.community_groups club where club.id = plan.group_id;

      update public.community_club_weekly_plans set
        next_index = case when position_now + 1 < amount then position_now + 1 else 0 end,
        enabled = repeats or position_now + 1 < amount,
        next_start_at = following
      where group_id = plan.group_id;
      made := made + 1;
    exception when others then
      raise warning 'Club weekly plan % failed: %', plan.group_id, sqlerrm;
      -- Tried again next week instead of every five minutes.
      update public.community_club_weekly_plans
      set next_start_at = private.next_club_week_start(now(), plan.weekday, plan.start_minute, plan.time_zone)
      where group_id = plan.group_id;
    end;
  end loop;

  -- A weekly challenge planned by hand takes the featured place when it starts.
  update public.community_groups club
  set featured_challenge_id = started.id, updated_at = now()
  from (
    select distinct on (c.group_id) c.group_id, c.id
    from public.community_group_challenges c
    where c.challenge_kind = 'weekly' and c.status not in ('cancelled', 'draft')
      and c.starts_at <= now() and c.ends_at > now()
    order by c.group_id, c.starts_at
  ) started
  where club.id = started.group_id
    and club.featured_challenge_id is distinct from started.id
    and not exists (
      select 1 from public.community_group_challenges current_one
      where current_one.id = club.featured_challenge_id
        and current_one.group_id = club.id
        and current_one.ends_at > now()
        and current_one.status not in ('cancelled', 'draft'));
  return made;
end;
$function$;
revoke all on function private.roll_club_weekly_plans() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'athlth-club-weekly-plans';
    perform cron.schedule('athlth-club-weekly-plans', '*/5 * * * *', 'select private.roll_club_weekly_plans();');
  end if;
end $$;
