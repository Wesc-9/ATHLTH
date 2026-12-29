-- The weekly challenge gets an ending, members can join every week by
-- themselves, and coaches are told about their role.

alter table public.community_group_challenges
  add column if not exists goal_reached_at timestamptz,
  add column if not exists closed_at timestamptz;
alter table public.community_group_members
  add column if not exists auto_join_weekly boolean not null default false;
alter table public.community_group_captains
  add column if not exists end_reminded_at timestamptz;

-- Weeks that are over already do not send anything now.
update public.community_group_challenges set closed_at = now()
  where challenge_kind = 'weekly' and closed_at is null and ends_at < now();
create index if not exists community_group_challenges_open_weekly_idx
  on public.community_group_challenges (ends_at) where challenge_kind = 'weekly' and closed_at is null;

alter table public.community_group_activity drop constraint if exists community_group_activity_kind_check;
alter table public.community_group_activity add constraint community_group_activity_kind_check
  check (kind in ('member_joined', 'announcement', 'event_created', 'challenge_created', 'event_joined',
    'competition_created', 'match_accepted', 'match_result', 'challenge_finished'));

-- ------------------------------------------------------------------- language
create or replace function private.reads_norwegian(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select d.language_code = 'nb' from public.notification_devices d
     where d.user_id = p_user and d.language_code is not null order by d.updated_at desc limit 1),
    (select p.value #>> '{}' = 'nb' from public.athlth_account_preferences p
     where p.user_id = p_user and p.key = 'settings.language'),
    true);
$$;
revoke all on function private.reads_norwegian(uuid) from public, anon, authenticated;

create or replace function private.club_goal_amount(p_value double precision, p_metric text, p_norwegian boolean)
returns text language sql immutable set search_path = '' as $$
  select case when p_norwegian then pg_catalog.replace(n.t, '.', ',') else n.t end || case p_metric
    when 'distance_km' then ' km' when 'active_minutes' then ' min' when 'strength_volume_kg' then ' kg'
    when 'strength_reps' then case when p_norwegian then ' repetisjoner' else ' reps' end
    else case when p_norwegian then case when n.t = '1' then ' økt' else ' økter' end
      else case when n.t = '1' then ' workout' else ' workouts' end end end
  from (select pg_catalog.regexp_replace(pg_catalog.round(p_value::numeric, 1)::text, '\.0$', '') t) n;
$$;
revoke all on function private.club_goal_amount(double precision, text, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------- every week
create or replace function public.set_club_weekly_auto_join(p_group_id uuid, p_enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
begin
  if actor is null or p_enabled is null then raise exception 'Authentication required'; end if;
  update public.community_group_members set auto_join_weekly = p_enabled
    where group_id = p_group_id and user_id = actor;
  if not found then raise exception 'Group membership required'; end if;
  if p_enabled then
    insert into public.community_group_challenge_participants(group_id, challenge_id, user_id, status)
    select c.group_id, c.id, actor, 'joined' from public.community_group_challenges c
    where c.group_id = p_group_id and c.challenge_kind = 'weekly'
      and c.status not in ('cancelled', 'draft') and c.ends_at > now()
    on conflict (challenge_id, user_id) do update set status = 'joined', joined_at = now()
      where public.community_group_challenge_participants.status = 'left';
  end if;
end $$;
revoke all on function public.set_club_weekly_auto_join(uuid, boolean) from public, anon;
grant execute on function public.set_club_weekly_auto_join(uuid, boolean) to authenticated;

create or replace function private.join_weekly_automatically() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.community_group_challenge_participants(group_id, challenge_id, user_id, status)
  select new.group_id, new.id, m.user_id, 'joined' from public.community_group_members m
  where m.group_id = new.group_id and m.auto_join_weekly
  on conflict (challenge_id, user_id) do nothing;
  return new;
end $$;
revoke all on function private.join_weekly_automatically() from public, anon, authenticated;
-- After the notice about the new challenge, so that a quiet Club stays quiet.
drop trigger if exists community_group_challenges_weekly_join on public.community_group_challenges;
create trigger community_group_challenges_weekly_join after insert on public.community_group_challenges
  for each row when (new.challenge_kind = 'weekly' and new.status not in ('cancelled', 'draft'))
  execute function private.join_weekly_automatically();

-- ------------------------------------------------------------- how it went
create or replace function private.club_challenge_notice(
  p_challenge public.community_group_challenges, p_user uuid, p_title text, p_message text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- Someone who joined hears about changes also in a quiet Club. This is not
  -- a change, so their choices decide.
  if exists (
    select 1 from public.community_group_notification_preferences pref
    where pref.group_id = p_challenge.group_id and pref.user_id = p_user
      and (pref.mode = 'muted' or not pref.challenges or coalesce(pref.muted_until > now(), false))) then
    return;
  end if;
  insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id, group_id)
  values (p_user, 'group_challenge', p_title, p_message, 'community_group_challenge', p_challenge.id, p_challenge.group_id);
end $$;
revoke all on function private.club_challenge_notice(public.community_group_challenges, uuid, text, text)
  from public, anon, authenticated;

create or replace function private.finish_club_weekly_challenges() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  week public.community_group_challenges%rowtype;
  person record;
  club_name text;
  total double precision;
  joined integer;
  reached integer;
  nb boolean;
  message text;
  closed integer := 0;
begin
  -- The Club reaches a shared goal while the week still runs.
  for week in
    select * from public.community_group_challenges c
    where c.challenge_kind = 'weekly' and c.closed_at is null and c.goal_reached_at is null
      and not c.goal_per_member and c.status not in ('cancelled', 'draft')
      and c.starts_at <= now() and c.ends_at > now()
      and (select coalesce(sum(w.contribution), 0) from public.community_group_challenge_workouts w
           where w.challenge_id = c.id and w.verification_status <> 'unverified') >= c.target_value
    limit 200 for update skip locked
  loop
    update public.community_group_challenges set goal_reached_at = now() where id = week.id;
    select g.name into club_name from public.community_groups g where g.id = week.group_id;
    for person in
      select p.user_id from public.community_group_challenge_participants p
      join public.community_group_members m on m.group_id = p.group_id and m.user_id = p.user_id
      where p.challenge_id = week.id and p.status in ('joined', 'completed')
    loop
      nb := private.reads_norwegian(person.user_id);
      perform private.club_challenge_notice(week, person.user_id,
        case when nb then club_name || ' er i mål 🎉' else club_name || ' made it 🎉' end,
        week.title || ': ' || case when nb then 'målet på ' else 'the goal of ' end
          || private.club_goal_amount(week.target_value, week.metric, nb)
          || case when nb then ' er nådd.' else ' is reached.' end);
    end loop;
  end loop;

  -- The morning after the week ended. Late workouts have been sent by then.
  for week in
    select * from public.community_group_challenges c
    where c.challenge_kind = 'weekly' and c.closed_at is null and c.ends_at < now() - interval '9 hours'
    order by c.ends_at limit 200 for update skip locked
  loop
    update public.community_group_challenges set closed_at = now() where id = week.id;
    closed := closed + 1;
    continue when week.status in ('cancelled', 'draft') or week.ends_at < now() - interval '3 days';
    select g.name into club_name from public.community_groups g where g.id = week.group_id;
    select coalesce(sum(w.contribution), 0) into total from public.community_group_challenge_workouts w
      where w.challenge_id = week.id and w.verification_status <> 'unverified';
    continue when total <= 0;
    select count(*), count(*) filter (where own.amount >= week.target_value) into joined, reached
    from public.community_group_challenge_participants p
    join public.community_group_members m on m.group_id = p.group_id and m.user_id = p.user_id
    left join lateral (
      select sum(w.contribution) amount from public.community_group_challenge_workouts w
      where w.challenge_id = week.id and w.user_id = p.user_id and w.verification_status <> 'unverified') own on true
    where p.challenge_id = week.id and p.status in ('joined', 'completed');

    insert into public.community_group_activity(group_id, actor_id, kind, entity_id, headline, detail)
    values (week.group_id, null, 'challenge_finished', week.id,
      left('Weekly challenge finished: ' || week.title, 180),
      case when week.goal_per_member then reached || ' / ' || joined || ' members'
        else pg_catalog.regexp_replace(pg_catalog.round(total::numeric, 1)::text, '\.0$', '') || ' / '
          || pg_catalog.regexp_replace(pg_catalog.round(week.target_value::numeric, 1)::text, '\.0$', '') end);

    for person in
      select p.user_id, coalesce(own.amount, 0) amount from public.community_group_challenge_participants p
      join public.community_group_members m on m.group_id = p.group_id and m.user_id = p.user_id
      left join lateral (
        select sum(w.contribution) amount from public.community_group_challenge_workouts w
        where w.challenge_id = week.id and w.user_id = p.user_id and w.verification_status <> 'unverified') own on true
      where p.challenge_id = week.id and p.status in ('joined', 'completed')
    loop
      nb := private.reads_norwegian(person.user_id);
      if week.goal_per_member then
        message := case when nb then reached || ' av ' || joined || ' nådde målet. Du fikk '
            else reached || ' of ' || joined || ' reached the goal. You got ' end
          || private.club_goal_amount(person.amount, week.metric, nb) || '.';
      else
        message := case when total >= week.target_value
            then case when nb then 'Vi klarte det: ' else 'We made it: ' end
            else case when nb then 'Vi kom til ' else 'We got to ' end end
          || private.club_goal_amount(total, week.metric, nb)
          || case when nb then ', målet var ' else ', the goal was ' end
          || private.club_goal_amount(week.target_value, week.metric, nb) || '.'
          || case when person.amount > 0 then case when nb then ' Du bidro med ' else ' You added ' end
            || private.club_goal_amount(person.amount, week.metric, nb) || '.' else '' end;
      end if;
      perform private.club_challenge_notice(week, person.user_id, club_name || ' · ' || week.title, message);
    end loop;
  end loop;
  return closed;
end $$;
revoke all on function private.finish_club_weekly_challenges() from public, anon, authenticated;

-- ------------------------------------------------------------------- coaches
create or replace function private.club_date(p_at timestamptz, p_norwegian boolean) returns text
language sql stable set search_path = '' as $$
  select case when p_norwegian then extract(day from l.d)::integer || '. ' ||
      (array['januar','februar','mars','april','mai','juni','juli','august','september','oktober','november','desember'])
      [extract(month from l.d)::integer]
    else pg_catalog.to_char(l.d, 'FMDD FMMonth') end
  from (select p_at at time zone 'Europe/Oslo' d) l;
$$;
revoke all on function private.club_date(timestamptz, boolean) from public, anon, authenticated;

create or replace function private.notify_club_coach(
  p_club uuid, p_user uuid, p_kind text, p_starts timestamptz, p_ends timestamptz) returns void
language plpgsql security definer set search_path = '' as $$
declare
  nb boolean := private.reads_norwegian(p_user);
  club_name text;
  body text;
begin
  if p_user is not distinct from auth.uid() then return; end if;
  select g.name into club_name from public.community_groups g where g.id = p_club;
  if p_kind = 'ending' then
    body := case when nb then 'Trenerrollen din varer til ' || private.club_date(p_ends, true) || '.'
      else 'Your coach role ends on ' || private.club_date(p_ends, false) || '.' end;
  else
    body := case when p_kind = 'changed'
        then case when nb then 'Trenerrollen din er endret' else 'Your coach role has changed' end
        else case when nb then 'Du er nå trener i klubben' else 'You are now a coach in the club' end end
      || case when p_starts > now() + interval '1 hour'
        then case when nb then ', fra ' else ', from ' end || private.club_date(p_starts, nb) else '' end
      || case when p_ends is not null
        then case when nb then ', til ' else ', until ' end || private.club_date(p_ends, nb) else '' end
      || case when nb then '. Du kan ta ut laget når klubben møter andre klubber.'
        else '. You can pick the team when the club meets other clubs.' end;
  end if;
  insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id, group_id)
  values (p_user, 'group_update', club_name, body, 'community_group_coach', p_club, p_club);
exception when others then
  -- A notice must never stop the change itself.
  raise warning 'club coach notice failed: %', sqlerrm;
end $$;
revoke all on function private.notify_club_coach(uuid, uuid, text, timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.community_set_captain(
  p_club uuid, p_user uuid, p_exercise uuid default null, p_starts timestamptz default now(),
  p_ends timestamptz default null, p_replaces uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not coalesce(private.can_manage_community_group(p_club), false)
     or not exists (select 1 from public.community_group_members m where m.group_id = p_club and m.user_id = p_user)
     or p_starts is null or (p_ends is not null and p_ends <= p_starts)
     or (p_exercise is not null and not exists (
       select 1 from public.exercise_catalog e where e.id = p_exercise and e.is_published)) then
    raise exception 'Invalid captain assignment';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('captain:' || p_club::text, 0));
  if p_replaces is not null then
    delete from public.community_group_captains
      where id = p_replaces and group_id = p_club and user_id = p_user;
    if not found then raise exception 'The coach role has changed'; end if;
  end if;
  -- One person has the same role once at a time. Others may have it too.
  if exists (
    select 1 from public.community_group_captains c
    where c.group_id = p_club and c.user_id = p_user and c.exercise_id is not distinct from p_exercise
      and pg_catalog.tstzrange(c.starts_at, c.ends_at, '[)') && pg_catalog.tstzrange(p_starts, p_ends, '[)')) then
    raise exception 'Captain periods overlap';
  end if;
  insert into public.community_group_captains(group_id, user_id, exercise_id, starts_at, ends_at)
  values (p_club, p_user, p_exercise, p_starts, p_ends);
  perform private.notify_club_coach(p_club, p_user,
    case when p_replaces is null then 'new' else 'changed' end, p_starts, p_ends);
end $$;

create or replace function private.remind_club_coaches() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  role public.community_group_captains%rowtype;
  sent integer := 0;
begin
  for role in
    select * from public.community_group_captains c
    where c.end_reminded_at is null and c.starts_at <= now()
      and c.ends_at > now() and c.ends_at < now() + interval '3 days'
      -- A role for a few days needs no reminder.
      and c.ends_at - c.starts_at > interval '5 days'
      and exists (select 1 from public.community_group_members m where m.group_id = c.group_id and m.user_id = c.user_id)
      -- Already extended with a new role.
      and not exists (select 1 from public.community_group_captains n where n.group_id = c.group_id
        and n.user_id = c.user_id and n.id <> c.id and (n.ends_at is null or n.ends_at > c.ends_at))
    limit 200 for update skip locked
  loop
    update public.community_group_captains set end_reminded_at = now() where id = role.id;
    perform private.notify_club_coach(role.group_id, role.user_id, 'ending', role.starts_at, role.ends_at);
    sent := sent + 1;
  end loop;
  return sent;
end $$;
revoke all on function private.remind_club_coaches() from public, anon, authenticated;

create or replace function public.arena_set_match_coach(p_match uuid, p_club uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.arena_club_match_proposals%rowtype;
  previous uuid;
  nb boolean;
begin
  select * into v from public.arena_club_match_proposals where id = p_match for update;
  if not found or auth.uid() is null or v.status not in ('pending','accepted')
     or p_club is null or p_club not in (v.challenger_club_id, v.opponent_club_id)
     or not coalesce(private.can_manage_community_group(p_club), false) then
    raise exception 'Only club managers can choose the coach';
  end if;
  if p_user is null then
    delete from public.arena_club_match_coaches where match_id = p_match and club_id = p_club;
    return;
  end if;
  if not exists (select 1 from public.community_group_members m
                 where m.group_id = p_club and m.user_id = p_user) then
    raise exception 'The coach must be a club member';
  end if;
  select c.user_id into previous from public.arena_club_match_coaches c
    where c.match_id = p_match and c.club_id = p_club;
  insert into public.arena_club_match_coaches(match_id, club_id, user_id)
  values (p_match, p_club, p_user)
  on conflict (match_id, club_id) do update set user_id = excluded.user_id;

  if p_user is distinct from auth.uid() and p_user is distinct from previous
     -- Several exercises are one match to the coach.
     and not (v.series_id is not null and exists (
       select 1 from public.arena_club_match_coaches c
       join public.arena_club_match_proposals other on other.id = c.match_id
       where other.series_id = v.series_id and c.match_id <> p_match and c.club_id = p_club and c.user_id = p_user)) then
    begin
      nb := private.reads_norwegian(p_user);
      insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id)
      values (p_user, 'arena_club_match',
        case when nb then 'Du er trener for laget' else 'You coach the team' end,
        case when p_club = v.challenger_club_id then v.challenger_name else v.opponent_name end
          || case when nb then ' mot ' else ' vs ' end
          || case when p_club = v.challenger_club_id then v.opponent_name else v.challenger_name end
          || case when nb then '. Ta ut laget før ' else '. Pick the team before ' end
          || private.club_date(coalesce(v.lineup_deadline, v.starts_at), nb) || '.',
        'arena_club_match', p_match);
    exception when others then
      raise warning 'match coach notice failed: %', sqlerrm;
    end;
  end if;
end $$;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname in ('athlth-club-weekly-finish', 'athlth-club-coach-reminders');
    perform cron.schedule('athlth-club-weekly-finish', '*/5 * * * *', 'select private.finish_club_weekly_challenges();');
    perform cron.schedule('athlth-club-coach-reminders', '12 8 * * *', 'select private.remind_club_coaches();');
  end if;
end $$;
