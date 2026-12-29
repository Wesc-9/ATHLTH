-- A weekly challenge can have one goal the club reaches together, or the same
-- goal for every member who joins, such as four workouts each.
alter table public.community_group_challenges
  add column if not exists goal_per_member boolean not null default false;

-- The app leaves out what is empty. Without defaults the server did not find the
-- function when a challenge or session had no activity or no picture.
do $$
declare
  target record;
  definition text;
  changed text;
begin
  for target in
    select p.oid, p.proname from pg_catalog.pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.pronargdefaults = 0
      and p.proname in ('create_community_group_challenge_v2', 'create_community_group_event_v2',
        'update_community_group_challenge_v2', 'update_community_group_event_v2',
        'create_community_group_weekly_challenge_v1')
  loop
    definition := pg_catalog.pg_get_functiondef(target.oid);
    changed := replace(replace(definition,
      'p_activity_config jsonb, p_options jsonb)',
      'p_activity_config jsonb DEFAULT NULL, p_options jsonb DEFAULT NULL)'),
      'p_image_url text, p_activity_config jsonb DEFAULT',
      'p_image_url text DEFAULT NULL, p_activity_config jsonb DEFAULT');
    if changed = definition then
      raise exception 'Unexpected arguments for %', target.proname;
    end if;
    execute changed;
  end loop;
end $$;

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
  if p_item ? 'each' and jsonb_typeof(p_item->'each') not in ('boolean', 'null') then
    return 'Invalid weekly goal';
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
    attempt_limit, route_verification_enabled, route_tolerance_meters, join_required, goal_per_member)
  values (
    p_id, p_group_id, p_creator, btrim(p_item->>'title'), coalesce(p_item->>'summary', ''),
    p_item->>'metric', (p_item->>'target')::double precision,
    p_starts_at, p_ends_at, nullif(p_item->>'image', ''),
    case when activity is not null then jsonb_build_object(
      'activity_type', activity,
      'mode', case when activity = 'strength' then 'strength' else 'free' end) end,
    'weekly', 'upcoming', 'group', null, 'cumulative', null, false, 100, true,
    coalesce((p_item->>'each')::boolean, false));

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

drop function if exists public.create_community_group_weekly_challenge_v2(
  uuid, uuid, text, text, text, double precision, timestamptz, timestamptz, text, jsonb, jsonb);
create function public.create_community_group_weekly_challenge_v2(
  p_id uuid,
  p_group_id uuid,
  p_title text,
  p_summary text,
  p_metric text,
  p_target_value double precision,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_image_url text default null,
  p_activity_config jsonb default null,
  p_options jsonb default null,
  p_goal_per_member boolean default false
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
    'image', p_image_url, 'activity', p_activity_config->>'activity_type',
    'each', case when p_goal_per_member then true end));
  problem := private.club_weekly_item_problem(item);
  if problem is not null then
    raise exception '%', problem;
  end if;
  perform private.insert_club_weekly_challenge(p_id, p_group_id, actor, item, p_starts_at, p_ends_at);
  return p_id;
end;
$function$;
revoke all on function public.create_community_group_weekly_challenge_v2(
  uuid, uuid, text, text, text, double precision, timestamptz, timestamptz, text, jsonb, jsonb, boolean)
  from public, anon;
grant execute on function public.create_community_group_weekly_challenge_v2(
  uuid, uuid, text, text, text, double precision, timestamptz, timestamptz, text, jsonb, jsonb, boolean)
  to authenticated;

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
        'activity', entry.value->>'activity',
        'each', case when (entry.value->>'each')::boolean then true end, 'image', nullif(entry.value->>'image', '')))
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
