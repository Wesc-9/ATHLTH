-- ATHLTH 3.4.3: club colours, a fuller club activity log, the "new club match"
-- notification, the match lobby (captains, line-up, bench, coach, ready
-- counts), cheers, monthly most active and club records.
-- Additive: released builds keep working and every existing value stays valid.

-- ------------------------------------------------------------------ colours
alter table public.community_groups
  drop constraint if exists community_groups_theme_key_check;
alter table public.community_groups
  add constraint community_groups_theme_key_check check (theme_key in (
    'midnight','black','white','red','blue','yellow','green','orange','purple',
    'emerald','ocean','cobalt','violet','sunset','ruby','graphite'));
alter table public.community_groups alter column theme_key set default 'midnight';
update public.community_groups set theme_key = 'midnight' where theme_key = 'emerald';

-- ------------------------------------------------------------------ activity
alter table public.community_group_activity
  drop constraint if exists community_group_activity_kind_check;
alter table public.community_group_activity
  add constraint community_group_activity_kind_check check (kind in (
    'member_joined','announcement','event_created','challenge_created',
    'event_joined','competition_created','match_accepted','match_result'));

create or replace function private.log_community_group_rsvp()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'going' then return new; end if;
  if tg_op = 'UPDATE' and old.status = 'going' then return new; end if;
  -- One line per member and session, however often they change their mind.
  if exists (select 1 from public.community_group_activity a
             where a.group_id = new.group_id and a.actor_id = new.user_id
               and a.kind = 'event_joined' and a.entity_id = new.event_id) then
    return new;
  end if;
  insert into public.community_group_activity(group_id, actor_id, kind, entity_id, headline)
  select new.group_id, new.user_id, 'event_joined', e.id, left('Joined session: ' || e.title, 180)
  from public.community_group_events e
  where e.id = new.event_id and e.creator_id is distinct from new.user_id;
  return new;
end $$;
revoke all on function private.log_community_group_rsvp() from public, anon, authenticated;
drop trigger if exists community_group_rsvp_activity on public.community_group_event_rsvps;
create trigger community_group_rsvp_activity
  after insert or update of status on public.community_group_event_rsvps
  for each row execute function private.log_community_group_rsvp();

create or replace function private.log_club_competition()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- Deferred, so a competition that belongs to a club match is already linked.
  if new.club_id is null
     or exists (select 1 from public.arena_club_event_links l where l.tournament_id = new.id)
     or not exists (select 1 from public.athlth_tournaments t where t.id = new.id)
     or not exists (select 1 from public.community_groups g where g.id = new.club_id) then
    return null;
  end if;
  insert into public.community_group_activity(group_id, actor_id, kind, entity_id, headline)
  values (new.club_id, new.owner_id, 'competition_created', new.id,
          left('New competition: ' || coalesce(new.title, ''), 180));
  return null;
end $$;
revoke all on function private.log_club_competition() from public, anon, authenticated;
drop trigger if exists athlth_tournament_club_activity on public.athlth_tournaments;
create constraint trigger athlth_tournament_club_activity
  after insert on public.athlth_tournaments
  deferrable initially deferred
  for each row execute function private.log_club_competition();

-- ------------------------------------------------------- club match: news
do $$
declare
  definition text;
begin
  select pg_get_constraintdef(oid) into definition
  from pg_constraint
  where conname = 'social_inbox_events_kind_check'
    and conrelid = 'public.social_inbox_events'::regclass;
  if definition is not null and definition not like '%arena_club_match%' then
    alter table public.social_inbox_events drop constraint social_inbox_events_kind_check;
    execute format(
      'alter table public.social_inbox_events add constraint social_inbox_events_kind_check check ((%s) or kind = %L)',
      substring(definition from '^CHECK \((.*)\)$'),
      'arena_club_match'
    );
  end if;
end $$;

create or replace function private.announce_club_match()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  months constant text[] := array['januar','februar','mars','april','mai','juni','juli',
    'august','september','oktober','november','desember'];
  weekdays constant text[] := array['mandag','tirsdag','onsdag','torsdag','fredag','lørdag','søndag'];
  deadline timestamptz := coalesce(new.registration_deadline, new.starts_at);
  local_start timestamp := new.starts_at at time zone 'Europe/Oslo';
  local_deadline timestamp := coalesce(new.registration_deadline, new.starts_at) at time zone 'Europe/Oslo';
  start_text text;
  deadline_text text;
  fixture_name text := left(new.challenger_name || ' – ' || new.opponent_name, 180);
begin
  if new.status = 'accepted' and (tg_op = 'INSERT' or old.status is distinct from 'accepted') then
    insert into public.community_group_activity(group_id, kind, entity_id, headline, detail)
    select g.id, 'match_accepted', new.id, fixture_name, new.title
    from public.community_groups g
    where g.id in (new.challenger_club_id, new.opponent_club_id);

    -- One notification per match or series, while sign-up is still open.
    if deadline > now() and not (
      new.series_id is not null and exists (
        select 1 from public.social_inbox_events e
        join public.arena_club_match_proposals p on p.id = e.entity_id
        where e.entity_type = 'arena_club_match' and p.series_id = new.series_id)
    ) then
      start_text := extract(day from local_start)::int || '. '
        || months[extract(month from local_start)::int];
      deadline_text := case
        when deadline < now() + interval '6 days'
          then weekdays[extract(isodow from local_deadline)::int]
        else extract(day from local_deadline)::int || '. '
          || months[extract(month from local_deadline)::int]
      end || ' kl. ' || to_char(local_deadline, 'HH24:MI');

      insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id)
      select distinct on (member.user_id)
        member.user_id,
        'arena_club_match',
        'Ny klubbkamp ⚔️',
        case when member.club_id = new.challenger_club_id
          then new.challenger_name || ' møter ' || new.opponent_name
          else new.opponent_name || ' møter ' || new.challenger_name
        end || ' ' || start_text || '. Meld deg på innen ' || deadline_text || '.',
        'arena_club_match',
        new.id
      from (
        select m.user_id, m.group_id as club_id from public.community_group_members m
        where m.group_id in (new.challenger_club_id, new.opponent_club_id)
        union
        select g.creator_id, g.id from public.community_groups g
        where g.id in (new.challenger_club_id, new.opponent_club_id)
      ) member
      order by member.user_id, member.club_id;
    end if;
  end if;

  if tg_op = 'UPDATE' and new.schedule_state = 'completed'
     and old.schedule_state is distinct from 'completed' then
    insert into public.community_group_activity(group_id, kind, entity_id, headline, detail)
    select g.id, 'match_result', new.id, fixture_name, new.title
    from public.community_groups g
    where g.id in (new.challenger_club_id, new.opponent_club_id);
  end if;

  return new;
end $$;
revoke all on function private.announce_club_match() from public, anon, authenticated;
drop trigger if exists arena_club_match_announcement on public.arena_club_match_proposals;
create trigger arena_club_match_announcement
  after insert or update of status, schedule_state on public.arena_club_match_proposals
  for each row execute function private.announce_club_match();

-- -------------------------------------------------------- club match: coach
create table if not exists public.arena_club_match_coaches (
  match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
  club_id uuid not null references public.community_groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  primary key (match_id, club_id)
);
alter table public.arena_club_match_coaches enable row level security;
revoke all on public.arena_club_match_coaches from anon, authenticated;

drop trigger if exists club_signal_coach on public.arena_club_match_coaches;
create trigger club_signal_coach
  after insert or update on public.arena_club_match_coaches
  for each row execute function private.club_signal_emit();

create or replace function public.arena_set_match_coach(p_match uuid, p_club uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.arena_club_match_proposals%rowtype;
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
  insert into public.arena_club_match_coaches(match_id, club_id, user_id)
  values (p_match, p_club, p_user)
  on conflict (match_id, club_id) do update set user_id = excluded.user_id;
end $$;
revoke all on function public.arena_set_match_coach(uuid, uuid, uuid) from public, anon;
grant execute on function public.arena_set_match_coach(uuid, uuid, uuid) to authenticated;

-- -------------------------------------------------------- club match: lobby
-- Both clubs see each other's captain, line-up, bench and coach as they are
-- picked. Who has signed up is named for your own club only; the other side
-- gets a count.
create or replace function public.arena_club_match_lobby(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v public.arena_club_match_proposals%rowtype;
  me uuid := auth.uid();
  club public.community_groups%rowtype;
  side uuid;
  own boolean;
  captain uuid;
  captain_source text;
  coach uuid;
  teams jsonb := '[]'::jsonb;
begin
  select * into v from public.arena_club_match_proposals where id = p_match;
  if not found or me is null or not (
    coalesce(private.can_manage_community_group(v.challenger_club_id), false)
    or coalesce(private.can_manage_community_group(v.opponent_club_id), false)
    or exists (select 1 from public.community_group_members m
               where m.user_id = me and m.group_id in (v.challenger_club_id, v.opponent_club_id))
  ) then
    raise exception 'Club membership required';
  end if;

  foreach side in array array[v.challenger_club_id, v.opponent_club_id] loop
    select * into club from public.community_groups where id = side;
    continue when not found;
    own := coalesce(private.can_manage_community_group(side), false)
      or exists (select 1 from public.community_group_members m where m.group_id = side and m.user_id = me);

    captain_source := 'match';
    select c.user_id into captain from public.arena_club_match_captains c
    where c.match_id = v.id and c.club_id = side;
    if captain is null then
      captain_source := 'club';
      select c.user_id into captain from public.community_group_captains c
      join public.community_group_members m on m.group_id = c.group_id and m.user_id = c.user_id
      where c.group_id = side and c.starts_at <= now() and (c.ends_at is null or c.ends_at > now())
        and (c.exercise_id is null or c.exercise_id = v.exercise_id)
      order by (c.exercise_id is not null) desc, c.starts_at desc
      limit 1;
    end if;

    select c.user_id into coach from public.arena_club_match_coaches c
    where c.match_id = v.id and c.club_id = side;

    teams := teams || jsonb_build_array(jsonb_build_object(
      'club_id', side,
      'name', case when side = v.challenger_club_id then v.challenger_name else v.opponent_name end,
      'image_url', club.image_url,
      'theme_key', club.theme_key,
      'own', own,
      'can_set_coach', coalesce(private.can_manage_community_group(side), false),
      'locked', exists (select 1 from public.arena_club_match_locks l
                        where l.match_id = v.id and l.club_id = side),
      'member_count', (select count(*) from public.community_group_members m where m.group_id = side),
      'ready_count', (select count(*) from public.arena_club_match_availability a
                      join public.community_group_members m on m.group_id = a.club_id and m.user_id = a.user_id
                      where a.match_id = v.id and a.club_id = side),
      'viewer_ready', exists (select 1 from public.arena_club_match_availability a
                              where a.match_id = v.id and a.club_id = side and a.user_id = me),
      'ready', case when own then coalesce((
          select jsonb_agg(jsonb_build_object('user_id', p.id, 'username', p.username,
            'name', p.display_name, 'avatar_url', p.avatar_url) order by a.created_at)
          from public.arena_club_match_availability a
          join public.community_group_members m on m.group_id = a.club_id and m.user_id = a.user_id
          join public.profiles p on p.id = a.user_id
          where a.match_id = v.id and a.club_id = side), '[]'::jsonb)
        else '[]'::jsonb end,
      'captain', (select jsonb_build_object('user_id', p.id, 'username', p.username,
          'name', case when own then p.display_name else p.username end,
          'avatar_url', p.avatar_url, 'source', captain_source)
        from public.profiles p where p.id = captain),
      'coach', (select jsonb_build_object('user_id', p.id, 'username', p.username,
          'name', case when own then p.display_name else p.username end, 'avatar_url', p.avatar_url)
        from public.profiles p where p.id = coach),
      'lineup', coalesce((
        select jsonb_agg(jsonb_build_object('slot', r.slot, 'user_id', p.id, 'username', p.username,
          'name', case when own then p.display_name else p.username end,
          'avatar_url', p.avatar_url, 'response', r.response) order by r.slot)
        from public.arena_club_match_roster r
        join public.profiles p on p.id = r.user_id
        where r.match_id = v.id and r.club_id = side and (own or r.response <> 'declined')), '[]'::jsonb),
      'bench', coalesce((
        select jsonb_agg(jsonb_build_object('user_id', p.id, 'username', p.username,
          'name', case when own then p.display_name else p.username end,
          'avatar_url', p.avatar_url) order by p.username)
        from public.arena_club_reserve_candidates c
        join public.profiles p on p.id = c.user_id
        where c.match_id = v.id and c.club_id = side), '[]'::jsonb)
    ));
  end loop;

  return jsonb_build_object('match_id', v.id, 'teams', teams);
end $$;
revoke all on function public.arena_club_match_lobby(uuid) from public, anon;
grant execute on function public.arena_club_match_lobby(uuid) to authenticated;

-- ------------------------------------------------------------------- cheers
create table if not exists public.community_group_activity_cheers (
  activity_id uuid not null references public.community_group_activity(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  group_id uuid not null references public.community_groups(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (activity_id, user_id)
);
create index if not exists community_group_activity_cheers_group_idx
  on public.community_group_activity_cheers(group_id);
alter table public.community_group_activity_cheers enable row level security;
revoke all on public.community_group_activity_cheers from anon, authenticated;
grant select, insert, delete on public.community_group_activity_cheers to authenticated;

drop policy if exists club_cheers_read on public.community_group_activity_cheers;
create policy club_cheers_read on public.community_group_activity_cheers
  for select to authenticated
  using (private.is_community_group_member(group_id, (select auth.uid())));
drop policy if exists club_cheers_add on public.community_group_activity_cheers;
create policy club_cheers_add on public.community_group_activity_cheers
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and private.is_community_group_member(group_id, (select auth.uid()))
    and exists (select 1 from public.community_group_activity a
                where a.id = activity_id and a.group_id = community_group_activity_cheers.group_id));
drop policy if exists club_cheers_remove on public.community_group_activity_cheers;
create policy club_cheers_remove on public.community_group_activity_cheers
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- ------------------------------------------------- records and most active
alter table public.community_group_member_workouts
  add column if not exists activity text,
  add column if not exists distance_meters double precision,
  add column if not exists duration_seconds integer,
  add column if not exists volume_kg double precision;

-- Records are opt-in per club: nothing is shown until the member says yes.
alter table public.community_group_members
  add column if not exists shares_records boolean not null default false;

create or replace function public.record_community_group_workout_details(
  p_workout_id uuid,
  p_completed_at timestamptz,
  p_activity text,
  p_distance_meters double precision,
  p_duration_seconds integer,
  p_volume_kg double precision
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
begin
  if actor is null then raise exception 'Authentication required'; end if;
  insert into public.community_group_member_workouts(
    group_id, user_id, workout_id, completed_at, activity, distance_meters, duration_seconds, volume_kg)
  select groups.group_id, actor, p_workout_id, p_completed_at,
    left(p_activity, 40),
    case when p_distance_meters > 0 and p_distance_meters <= 1000000 then p_distance_meters end,
    case when p_duration_seconds > 0 and p_duration_seconds <= 172800 then p_duration_seconds end,
    case when p_volume_kg > 0 and p_volume_kg <= 1000000 then p_volume_kg end
  from (
    select gm.group_id from public.community_group_members gm where gm.user_id = actor
    union
    select g.id from public.community_groups g where g.creator_id = actor
  ) as groups
  on conflict (group_id, user_id, workout_id) do update set
    completed_at = excluded.completed_at,
    activity = excluded.activity,
    distance_meters = excluded.distance_meters,
    duration_seconds = excluded.duration_seconds,
    volume_kg = excluded.volume_kg;
end $$;
revoke all on function public.record_community_group_workout_details(uuid,timestamptz,text,double precision,integer,double precision) from public, anon;
grant execute on function public.record_community_group_workout_details(uuid,timestamptz,text,double precision,integer,double precision) to authenticated;

create or replace function public.set_community_group_record_sharing(p_group_id uuid, p_share boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or p_share is null then raise exception 'Authentication required'; end if;
  update public.community_group_members set shares_records = p_share
  where group_id = p_group_id and user_id = auth.uid();
  if not found then raise exception 'Group membership required'; end if;
end $$;
revoke all on function public.set_community_group_record_sharing(uuid, boolean) from public, anon;
grant execute on function public.set_community_group_record_sharing(uuid, boolean) to authenticated;

create or replace function public.get_community_group_records(p_group_id uuid)
returns table(record_key text, user_id uuid, value double precision, completed_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if auth.uid() is null or not (
    private.is_community_group_member(p_group_id, auth.uid())
    or exists (select 1 from public.community_groups g where g.id = p_group_id and g.creator_id = auth.uid())
  ) then
    raise exception 'Group membership required';
  end if;
  return query
  with shared as (
    select w.user_id, w.activity, w.distance_meters, w.duration_seconds, w.volume_kg, w.completed_at
    from public.community_group_member_workouts w
    join public.community_group_members m
      on m.group_id = w.group_id and m.user_id = w.user_id and m.shares_records
    where w.group_id = p_group_id
  ), candidates as (
    select 'longest_run'::text as record_key, s.user_id, s.distance_meters as value, s.completed_at
    from shared s where s.activity = 'running' and s.distance_meters is not null
    union all
    select 'longest_ride', s.user_id, s.distance_meters, s.completed_at
    from shared s where s.activity = 'cycling' and s.distance_meters is not null
    union all
    select 'longest_walk', s.user_id, s.distance_meters, s.completed_at
    from shared s where s.activity = 'walking' and s.distance_meters is not null
    union all
    select 'longest_session', s.user_id, s.duration_seconds::double precision, s.completed_at
    from shared s where s.duration_seconds is not null
    union all
    select 'most_volume', s.user_id, s.volume_kg, s.completed_at
    from shared s where s.volume_kg is not null
  )
  select distinct on (c.record_key) c.record_key, c.user_id, c.value, c.completed_at
  from candidates c
  order by c.record_key, c.value desc, c.completed_at;
end $$;
revoke all on function public.get_community_group_records(uuid) from public, anon;
grant execute on function public.get_community_group_records(uuid) to authenticated;

create or replace function public.get_community_group_monthly_top(p_group_id uuid)
returns table(month_start date, user_id uuid, workout_count bigint)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  since_at timestamptz := (date_trunc('month', now() at time zone 'Europe/Oslo') - interval '5 months')
    at time zone 'Europe/Oslo';
begin
  if auth.uid() is null or not (
    private.is_community_group_member(p_group_id, auth.uid())
    or exists (select 1 from public.community_groups g where g.id = p_group_id and g.creator_id = auth.uid())
  ) then
    raise exception 'Group membership required';
  end if;
  return query
  with members as (
    select gm.user_id from public.community_group_members gm where gm.group_id = p_group_id
    union
    select g.creator_id from public.community_groups g where g.id = p_group_id
  ), done as (
    select w.user_id, w.workout_id, w.completed_at as done_at
    from public.community_group_member_workouts w
    where w.group_id = p_group_id and w.completed_at >= since_at
    union
    select cw.user_id, cw.workout_id, cw.created_at
    from public.community_group_challenge_workouts cw
    join public.community_group_challenges c on c.id = cw.challenge_id
    where c.group_id = p_group_id and cw.created_at >= since_at
      and cw.verification_status <> 'unverified' and coalesce(cw.is_manual, false) = false
  ), counted as (
    select date_trunc('month', d.done_at at time zone 'Europe/Oslo')::date as month_start,
           d.user_id, count(distinct d.workout_id)::bigint as workout_count
    from done d join members m on m.user_id = d.user_id
    group by 1, 2
  )
  select distinct on (c.month_start) c.month_start, c.user_id, c.workout_count
  from counted c
  order by c.month_start desc, c.workout_count desc, c.user_id;
end $$;
revoke all on function public.get_community_group_monthly_top(uuid) from public, anon;
grant execute on function public.get_community_group_monthly_top(uuid) to authenticated;
