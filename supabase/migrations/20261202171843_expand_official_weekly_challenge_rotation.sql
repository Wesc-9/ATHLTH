-- One deterministic rotation definition for new and already scheduled future weeks.
-- No change to the supported scoring kinds or existing participation records.
create or replace function private.official_weekly_rotation_definition(p_week_start date)
returns table(title text, subtitle text, kind text, target_value double precision)
language sql immutable strict
set search_path = ''
as $rotation$
  with seasonal(priority, day_key, title, subtitle, kind, target_value) as (
    values
      (0, '01-01', 'New Year Kickoff', 'Start the year with 10 km of running or walking.', 'distance', 10::double precision),
      (1, '02-14', 'Heart Run', 'Collect two hours of movement at your own pace this Valentine week.', 'minutes', 120::double precision),
      (2, '05-17', '17. mai Miles', 'Celebrate Norway with 17 km of running or walking across the week.', 'distance', 17::double precision),
      (3, '10-31', 'Halloween Night Run', 'Complete three runs or walks during Halloween week, in daylight or darkness.', 'sessions', 3::double precision),
      (4, '12-24', 'Christmas Run', 'Enjoy 90 minutes of running or walking during Christmas week.', 'minutes', 90::double precision),
      (5, '12-31', 'Finish Strong', 'Finish the year with 30 km across several runs or walks.', 'distance', 30::double precision)
  ), core(slot, title, subtitle, kind, target_value) as (
    values
      (0, 'Fresh Start', 'Run or walk 10 km at your own pace.', 'distance', 10::double precision),
      (1, 'Steady Four', 'Complete four runs or walks, with rest as needed.', 'sessions', 4::double precision),
      (2, 'Endurance Hours', 'Build up four hours of running or walking over the week.', 'minutes', 240::double precision),
      (3, 'Three-Day Rhythm', 'Run or walk on three consecutive days.', 'streak', 3::double precision),
      (4, 'Half Marathon Week', 'Collect 21 km over several runs or walks, not one continuous effort.', 'distance', 21::double precision),
      (5, 'Community Distance Cup', 'Aim for 35 km across the week and compare progress on the leaderboard.', 'distance', 35::double precision),
      (6, 'Easy Ninety', 'Collect 90 minutes of easy running or walking.', 'minutes', 90::double precision),
      (7, 'Four-Day Flow', 'Record a run or walk on four consecutive days.', 'streak', 4::double precision),
      (8, 'Five Sessions', 'Complete five runs or walks; easy sessions count too.', 'sessions', 5::double precision),
      (9, 'Gentle Ten', 'Spread 10 km of running or walking across the week.', 'distance', 10::double precision),
      (10, 'Time Challenge', 'Collect three hours of running or walking this week.', 'minutes', 180::double precision),
      (11, 'Distance 40', 'An optional stretch goal for experienced athletes: 40 km across the week.', 'distance', 40::double precision),
      (12, 'Two to Start', 'Make time for two runs or walks.', 'sessions', 2::double precision),
      (13, 'Community 25', 'Run or walk 25 km and follow the shared leaderboard.', 'distance', 25::double precision),
      (14, 'Five-Day Streak', 'Build a five-day streak with easy runs or walks.', 'streak', 5::double precision),
      (15, 'One Hour', 'Collect one hour of running or walking at your own pace.', 'minutes', 60::double precision),
      (16, 'Active 150', 'Collect 150 minutes of running or walking.', 'minutes', 150::double precision),
      (17, 'Community Session Cup', 'Aim for six runs or walks across the week; keep easy days easy.', 'sessions', 6::double precision),
      (18, 'Short and Sweet', 'Collect eight kilometres through any mix of running and walking.', 'distance', 8::double precision),
      (19, 'Steady 20', 'Collect 20 km across the week without a pace requirement.', 'distance', 20::double precision),
      (20, 'Community Time Cup', 'Aim for five hours of running or walking; compare progress on the leaderboard.', 'minutes', 300::double precision),
      (21, 'Two-Day Spark', 'Run or walk on two consecutive days.', 'streak', 2::double precision),
      (22, 'Four Session Challenge', 'Complete four runs or walks at your own pace.', 'sessions', 4::double precision),
      (23, 'Three to Thrive', 'Complete three runs or walks, with rest between sessions as needed.', 'sessions', 3::double precision),
      (24, 'Two Active Hours', 'Collect two hours of running or walking.', 'minutes', 120::double precision),
      (25, '30K Challenge', 'Build up 30 km across the week, with easy days and rest as needed.', 'distance', 30::double precision)
  ), candidates as (
    select s.priority, s.title, s.subtitle, s.kind, s.target_value
    from seasonal s
    where exists (
      select 1 from generate_series(0, 6) as offset_days(n)
      where to_char(p_week_start + offset_days.n, 'MM-DD') = s.day_key
    )
    union all
    select 100, c.title, c.subtitle, c.kind, c.target_value from core c
    where c.slot = mod(extract(week from p_week_start)::integer - 1, 26)
  )
  select c.title, c.subtitle, c.kind, c.target_value from candidates c
  order by c.priority limit 1;
$rotation$;

revoke all on function private.official_weekly_rotation_definition(date) from public, anon, authenticated;

-- Fast-path the year-ahead Weekly Challenge filler so every signed-in
-- client may safely call it during refresh without scanning all 53 slots.
-- The first client after a new calendar week extends the horizon by one week.

create or replace function public.ensure_official_weekly_challenge_horizon(
  p_weeks_ahead integer default 52
)
returns integer
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  v_first_week date;
  v_required_end timestamptz;
  v_week_start date;
  v_week_end date;
  v_start_at timestamptz;
  v_end_at timestamptz;
  v_week_number integer;
  v_slot integer;
  v_title text;
  v_subtitle text;
  v_kind text;
  v_target double precision;
  v_palette text;
  v_scene text;
  v_light text;
  v_energy text;
  v_variant integer;
  v_hero text;
  v_inserted integer := 0;
begin
  if p_weeks_ahead < 4 or p_weeks_ahead > 52 then
    raise exception 'p_weeks_ahead must be between 4 and 52';
  end if;

  v_first_week :=
    date_trunc(
      'week',
      timezone('Europe/Oslo', now())
    )::date;

  v_required_end :=
    ((v_first_week + ((p_weeks_ahead + 1) * 7))::timestamp
      at time zone 'Europe/Oslo');

  -- Most refreshes return here. Once the horizon falls short by a week,
  -- the first caller takes the advisory lock and extends it again.
  if exists (
      select 1
      from public.official_weekly_challenges c
      where c.starts_at <= now()
        and c.ends_at > now()
    )
    and coalesce(
      (
        select max(c.ends_at)
        from public.official_weekly_challenges c
        where c.ends_at > now()
      ),
      '-infinity'::timestamptz
    ) >= v_required_end
  then
    return 0;
  end if;

  perform pg_advisory_xact_lock(
    hashtext('athlth_official_weekly_challenge_horizon')
  );

  -- Re-check after waiting for another client that may have filled it.
  if exists (
      select 1
      from public.official_weekly_challenges c
      where c.starts_at <= now()
        and c.ends_at > now()
    )
    and coalesce(
      (
        select max(c.ends_at)
        from public.official_weekly_challenges c
        where c.ends_at > now()
      ),
      '-infinity'::timestamptz
    ) >= v_required_end
  then
    return 0;
  end if;

  for v_slot in 0..p_weeks_ahead loop
    v_week_start := v_first_week + (v_slot * 7);
    v_week_end := v_week_start + 7;

    v_start_at :=
      (v_week_start::timestamp at time zone 'Europe/Oslo');
    v_end_at :=
      (v_week_end::timestamp at time zone 'Europe/Oslo');

    if exists (
      select 1
      from public.official_weekly_challenges c
      where c.starts_at < v_end_at
        and c.ends_at > v_start_at
    ) then
      continue;
    end if;

    v_week_number :=
      extract(week from v_week_start)::integer;

    select d.title, d.subtitle, d.kind, d.target_value
    into v_title, v_subtitle, v_kind, v_target
    from private.official_weekly_rotation_definition(v_week_start) d;

    v_palette :=
      case mod(v_week_number, 4)
        when 0 then 'sage'
        when 1 then 'amber'
        when 2 then 'blue'
        else 'violet'
      end;
    v_scene :=
      case mod(v_week_number, 3)
        when 0 then 'mountain'
        when 1 then 'city'
        else 'coast'
      end;
    v_light :=
      case mod(v_week_number, 3)
        when 0 then 'sunrise'
        when 1 then 'daylight'
        else 'golden-hour'
      end;
    v_energy :=
      case v_kind
        when 'streak' then 'bright'
        when 'sessions' then 'steady'
        when 'minutes' then 'endurance'
        else 'forward'
      end;
    v_variant := mod(v_week_number, 4) + 1;

    v_hero := format(
      'athlth-cover://v1?palette=%s&scene=%s&light=%s&motif=route&energy=%s&variant=%s',
      v_palette,
      v_scene,
      v_light,
      v_energy,
      v_variant
    );

    insert into public.official_weekly_challenges (
      id,
      title,
      subtitle,
      kind,
      target_value,
      starts_at,
      ends_at,
      hero_asset,
      source,
      created_by,
      created_at,
      updated_at
    )
    values (
      gen_random_uuid(),
      v_title,
      v_subtitle,
      v_kind,
      v_target,
      v_start_at,
      v_end_at,
      v_hero,
      'rotation',
      null,
      now(),
      now()
    );

    v_inserted := v_inserted + 1;
  end loop;

  return v_inserted;
end;
$$;

revoke all on function public.ensure_official_weekly_challenge_horizon(integer)
from public, anon;

grant execute on function public.ensure_official_weekly_challenge_horizon(integer)
to authenticated;

-- Preserve IDs, dates, cover art, all manual/AI challenges, history, and any
-- future challenge that already has a participant. Lock briefly against
-- concurrent enrolment and rotation maintenance.
-- One DO statement provides a single transaction even when the migration
-- runner executes each top-level statement separately. Both locks remain
-- held until the participant check and update have finished.
do $refresh_unjoined_rotation$
begin
  perform pg_advisory_xact_lock(hashtext('athlth_official_weekly_challenge_horizon'));
  lock table public.official_weekly_challenges, public.official_weekly_challenge_participants in share row exclusive mode;

  with eligible as (
  select c.id, d.title, d.subtitle, d.kind, d.target_value
  from public.official_weekly_challenges c
  cross join lateral private.official_weekly_rotation_definition(
    timezone('Europe/Oslo', c.starts_at)::date
  ) d
  where c.source = 'rotation' and c.starts_at > now()
    and not exists (
      select 1 from public.official_weekly_challenge_participants p where p.challenge_id = c.id
    )
)
update public.official_weekly_challenges c
set title = e.title, subtitle = e.subtitle, kind = e.kind,
    target_value = e.target_value, updated_at = now()
from eligible e
where c.id = e.id and (c.title, c.subtitle, c.kind, c.target_value)
  is distinct from (e.title, e.subtitle, e.kind, e.target_value);
end;
$refresh_unjoined_rotation$;
