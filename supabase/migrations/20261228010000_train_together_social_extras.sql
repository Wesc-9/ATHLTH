-- Train Together extras: waitlist, friends of friends, usual training times,
-- training partners, and the 18+ rule for workouts shown to strangers.
-- Existing app builds keep working.

-- ---------------------------------------------------------------- friends of friends

alter table public.train_together_posts
  drop constraint if exists train_together_posts_visibility_check;
alter table public.train_together_posts
  add constraint train_together_posts_visibility_check
  check (visibility in ('public','friends','extended','club'));

create or replace function private.can_discover_train_together(
  p_creator uuid, p_visibility text, p_group uuid
)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
    and not private.is_blocked(p_creator)
    and (
      p_visibility = 'public'
      or (p_visibility = 'friends' and private.are_friends(p_creator))
      or (p_visibility = 'extended'
          and (private.are_friends(p_creator) or private.mutual_friend_count(p_creator) > 0))
      or (p_visibility = 'club' and p_group is not null and exists (
            select 1 from public.community_group_members m
            where m.group_id = p_group and m.user_id = (select auth.uid())))
    );
$$;

-- ---------------------------------------------------------------- 18+ for strangers

-- App builds that know about audiences always send "visibility". Older builds
-- never do and keep publishing as before.
create or replace function private.require_train_together_adult(p_visibility text)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p_visibility in ('public','extended') and not exists (
    select 1 from public.train_together_adult_confirmations c
    where c.user_id = (select auth.uid())
  ) then
    raise exception 'Confirm that you are 18 or older before opening a workout to people you do not know';
  end if;
end $$;
revoke all on function private.require_train_together_adult(text) from public, anon;
grant execute on function private.require_train_together_adult(text) to authenticated;

create or replace function private.guard_train_together_adult_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.visibility is distinct from old.visibility then
    perform private.require_train_together_adult(new.visibility);
  end if;
  return new;
end $$;
revoke all on function private.guard_train_together_adult_change() from public, anon, authenticated;
drop trigger if exists train_together_posts_adult_change on public.train_together_posts;
create trigger train_together_posts_adult_change
before update of visibility on public.train_together_posts
for each row execute function private.guard_train_together_adult_change();

create or replace function public.publish_train_together_post(p_post jsonb, p_meetup jsonb default null)
returns uuid
language plpgsql
set search_path = pg_catalog, public
as $$
declare
    v_actor uuid := (select auth.uid());
    v_post_id uuid;
    v_repeat boolean := coalesce((p_post ->> 'repeat_weekly')::boolean, false);
begin
    if v_actor is null then
        raise exception 'Authentication required';
    end if;
    if p_post is null or jsonb_typeof(p_post) <> 'object' then
        raise exception 'Invalid Train Together workout';
    end if;
    if nullif(p_post ->> 'creator_id', '')::uuid is distinct from v_actor then
        raise exception 'Cannot publish another athlete''s workout';
    end if;
    if p_post ? 'visibility' then
        perform private.require_train_together_adult(p_post ->> 'visibility');
    end if;

    insert into public.train_together_posts (
        id, creator_id, creator_display_name, creator_username,
        creator_avatar_url, title, workout_kind, scheduled_start,
        duration_minutes, distance_kilometers, level, broad_area,
        note, max_guests, accepted_guests, status,
        participation_mode, join_policy, workout_payload,
        source_planned_session_id, visibility, audience_group_id,
        format, pace_groups, repeat_weekly, series_id
    ) values (
        (p_post ->> 'id')::uuid,
        v_actor,
        p_post ->> 'creator_display_name',
        p_post ->> 'creator_username',
        p_post ->> 'creator_avatar_url',
        p_post ->> 'title',
        p_post ->> 'workout_kind',
        (p_post ->> 'scheduled_start')::timestamptz,
        (p_post ->> 'duration_minutes')::integer,
        (p_post ->> 'distance_kilometers')::double precision,
        coalesce(p_post ->> 'level', 'all'),
        p_post ->> 'broad_area',
        p_post ->> 'note',
        (p_post ->> 'max_guests')::integer,
        0,
        'open',
        coalesce(p_post ->> 'participation_mode', 'physical'),
        coalesce(p_post ->> 'join_policy', 'request'),
        nullif(p_post -> 'workout_payload', 'null'::jsonb),
        nullif(p_post ->> 'source_planned_session_id', '')::uuid,
        coalesce(p_post ->> 'visibility', 'public'),
        nullif(p_post ->> 'audience_group_id', '')::uuid,
        coalesce(p_post ->> 'format', 'partner'),
        nullif(p_post -> 'pace_groups', 'null'::jsonb),
        v_repeat,
        case when v_repeat then (p_post ->> 'id')::uuid end
    ) returning id into v_post_id;

    if p_meetup is not null then
        if jsonb_typeof(p_meetup) <> 'object' then
            raise exception 'Invalid Train Together meetup';
        end if;
        if nullif(p_meetup ->> 'creator_id', '')::uuid is distinct from v_actor
           or nullif(p_meetup ->> 'post_id', '')::uuid is distinct from v_post_id then
            raise exception 'Meetup must belong to the published workout';
        end if;
        insert into public.train_together_post_meetups (
            post_id, creator_id, meeting_name, meeting_address,
            meeting_latitude, meeting_longitude, meeting_details
        ) values (
            v_post_id,
            v_actor,
            p_meetup ->> 'meeting_name',
            p_meetup ->> 'meeting_address',
            (p_meetup ->> 'meeting_latitude')::double precision,
            (p_meetup ->> 'meeting_longitude')::double precision,
            p_meetup ->> 'meeting_details'
        );
    end if;
    return v_post_id;
end;
$$;

-- ---------------------------------------------------------------- waitlist

create table if not exists public.train_together_waitlist (
  post_id uuid not null references public.train_together_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
alter table public.train_together_waitlist enable row level security;
revoke all on public.train_together_waitlist from anon, authenticated;
grant select on public.train_together_waitlist to authenticated;
drop policy if exists train_together_waitlist_read on public.train_together_waitlist;
create policy train_together_waitlist_read
on public.train_together_waitlist for select to authenticated
using (user_id = (select auth.uid()));

create or replace function public.set_train_together_waitlist(p_post_id uuid, p_waiting boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  post_row public.train_together_posts%rowtype;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;
  if not coalesce(p_waiting, false) then
    delete from public.train_together_waitlist where post_id = p_post_id and user_id = actor;
    return;
  end if;
  select * into post_row from public.train_together_posts where id = p_post_id for share;
  if post_row.id is null
     or post_row.creator_id = actor
     or post_row.status <> 'full'
     or post_row.scheduled_start <= now()
     or private.is_blocked(post_row.creator_id)
     or exists (select 1 from public.train_together_requests r
                where r.post_id = p_post_id and r.requester_id = actor and r.state = 'accepted')
     or not (
       private.can_discover_train_together(post_row.creator_id, post_row.visibility, post_row.audience_group_id)
       or private.has_train_together_invite(post_row.id)
     ) then
    raise exception 'The waitlist is not available for this workout';
  end if;
  insert into public.train_together_waitlist (post_id, user_id)
  values (p_post_id, actor)
  on conflict (post_id, user_id) do nothing;
end $$;

-- A free spot is announced to everyone waiting; the first to join gets it.
-- Nobody is signed up without choosing to.
create or replace function private.notify_train_together_waitlist()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'full' and new.status = 'open' and new.scheduled_start > now() then
    insert into public.social_inbox_events (
      recipient_id, actor_id, kind, title, message, entity_type, entity_id
    )
    select w.user_id, new.creator_id, 'train_together_spot',
      case when nb.yes then 'Ledig plass' else 'A spot opened up' end,
      case when nb.yes then 'Det er ledig plass på ' || new.title || '. Førstemann får den.'
           else 'A spot opened up for ' || new.title || '. First come, first served.' end,
      'train_together_post', new.id
    from public.train_together_waitlist w
    cross join lateral (
      select exists (select 1 from public.notification_devices d
                     where d.user_id = w.user_id and d.language_code = 'nb') as yes
    ) nb
    where w.post_id = new.id
      and not exists (select 1 from public.user_blocks b
                      where (b.blocker_id = new.creator_id and b.blocked_id = w.user_id)
                         or (b.blocker_id = w.user_id and b.blocked_id = new.creator_id));
  end if;
  return new;
end $$;
revoke all on function private.notify_train_together_waitlist() from public, anon, authenticated;
drop trigger if exists train_together_posts_waitlist on public.train_together_posts;
create trigger train_together_posts_waitlist
after update of status on public.train_together_posts
for each row execute function private.notify_train_together_waitlist();

create or replace function private.clear_train_together_waitlist()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.state = 'accepted' then
    delete from public.train_together_waitlist
    where post_id = new.post_id and user_id = new.requester_id;
  end if;
  return new;
end $$;
revoke all on function private.clear_train_together_waitlist() from public, anon, authenticated;
drop trigger if exists train_together_requests_waitlist on public.train_together_requests;
create trigger train_together_requests_waitlist
after insert or update of state on public.train_together_requests
for each row execute function private.clear_train_together_waitlist();

create or replace function public.train_together_waitlist_counts(p_post_ids uuid[])
returns table (post_id uuid, waiting integer)
language sql stable security definer set search_path = '' as $$
  select p.id, count(w.user_id)::integer
  from public.train_together_posts p
  join public.train_together_waitlist w on w.post_id = p.id
  where (select auth.uid()) is not null
    and p.id = any(p_post_ids[1:200])
    and (p.creator_id = (select auth.uid())
         or private.has_train_together_request(p.id)
         or private.has_train_together_invite(p.id)
         or private.can_discover_train_together(p.creator_id, p.visibility, p.audience_group_id))
  group by p.id;
$$;

do $$
declare
  definition text;
begin
  select pg_get_constraintdef(oid) into definition
  from pg_constraint
  where conname = 'social_inbox_events_kind_check'
    and conrelid = 'public.social_inbox_events'::regclass;
  if definition is not null and definition not like '%train_together_spot%' then
    alter table public.social_inbox_events drop constraint social_inbox_events_kind_check;
    execute format(
      'alter table public.social_inbox_events add constraint social_inbox_events_kind_check check ((%s) or kind = %L)',
      substring(definition from '^CHECK \((.*)\)$'),
      'train_together_spot'
    );
  end if;
end $$;

-- ---------------------------------------------------------------- usual training times

-- Opt-in, never shown to strangers.
create table if not exists public.train_together_habits (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  sports text[] not null check (
    cardinality(sports) between 1 and 4
    and sports <@ array['running','walking','strength','custom']::text[]),
  days smallint[] not null check (
    cardinality(days) between 1 and 7 and days <@ array[1,2,3,4,5,6,7]::smallint[]),
  dayparts text[] not null check (
    cardinality(dayparts) between 1 and 3
    and dayparts <@ array['morning','day','evening']::text[]),
  area text not null check (char_length(btrim(area)) between 2 and 80),
  audience text not null default 'friends' check (audience in ('friends','club')),
  updated_at timestamptz not null default now()
);
alter table public.train_together_habits enable row level security;
revoke all on public.train_together_habits from anon, authenticated;
grant select, insert, update, delete on public.train_together_habits to authenticated;
drop policy if exists train_together_habits_own on public.train_together_habits;
create policy train_together_habits_own
on public.train_together_habits for all to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create or replace function public.list_train_together_habits()
returns table (
  user_id uuid, display_name text, username text, avatar_url text, relation text,
  sports text[], days smallint[], dayparts text[], area text
)
language sql stable security definer set search_path = '' as $$
  select h.user_id,
    coalesce(nullif(btrim(c.display_name), ''), c.username::text, 'ATHLTH Athlete'),
    c.username::text, c.avatar_url,
    case when f.friend then 'friend' else 'club' end,
    h.sports, h.days, h.dayparts, h.area
  from public.train_together_habits h
  join public.social_profile_cards c on c.user_id = h.user_id
  cross join lateral (
    select private.are_friends(h.user_id) as friend,
      private.shares_community_group(h.user_id) as club
  ) f
  where (select auth.uid()) is not null
    and h.user_id <> (select auth.uid())
    and not private.is_blocked(h.user_id)
    and (f.friend or (h.audience = 'club' and f.club))
  order by f.friend desc, h.updated_at desc
  limit 100;
$$;

-- ---------------------------------------------------------------- training partners

-- Workouts both athletes signed up for (hosted or accepted), and the number
-- of consecutive weeks up to now with at least one of them.
create or replace function public.list_train_together_partners()
returns table (
  user_id uuid, display_name text, avatar_url text,
  workouts integer, week_streak integer, last_workout timestamptz
)
language sql stable security definer set search_path = '' as $$
  with mine as (
    select p.id, p.creator_id, p.scheduled_start
    from public.train_together_posts p
    where (select auth.uid()) is not null
      and p.status <> 'cancelled'
      and p.scheduled_start < now()
      and p.scheduled_start > now() - interval '1 year'
      and (p.creator_id = (select auth.uid()) or exists (
            select 1 from public.train_together_requests r
            where r.post_id = p.id and r.requester_id = (select auth.uid()) and r.state = 'accepted'))
  ), together as (
    select m.id, x.partner, m.scheduled_start
    from mine m
    cross join lateral (
      select m.creator_id as partner
      union
      select r.requester_id from public.train_together_requests r
      where r.post_id = m.id and r.state = 'accepted'
    ) x
    where x.partner <> (select auth.uid())
      and exists (select 1 from public.train_together_requests g
                  where g.post_id = m.id and g.state = 'accepted')
      and not private.is_blocked(x.partner)
  ), weeks as (
    select distinct t.partner,
      date_trunc('week', t.scheduled_start at time zone 'Europe/Oslo')::date as week
    from together t
  ), runs as (
    select w.partner, w.week,
      w.week + (7 * (row_number() over (partition by w.partner order by w.week desc))::integer) as anchor
    from weeks w
  ), streaks as (
    select r.partner, count(*)::integer as length
    from runs r
    group by r.partner, r.anchor
    having max(r.week) >= date_trunc('week', now() at time zone 'Europe/Oslo')::date - 7
  )
  select t.partner,
    coalesce(nullif(btrim(c.display_name), ''), c.username::text, 'ATHLTH Athlete'),
    c.avatar_url,
    count(*)::integer,
    coalesce((select max(s.length) from streaks s where s.partner = t.partner), 0),
    max(t.scheduled_start)
  from together t
  join public.social_profile_cards c on c.user_id = t.partner
  group by t.partner, c.display_name, c.username, c.avatar_url
  order by count(*) desc, max(t.scheduled_start) desc
  limit 20;
$$;

revoke all on function public.set_train_together_waitlist(uuid, boolean) from public, anon;
revoke all on function public.train_together_waitlist_counts(uuid[]) from public, anon;
revoke all on function public.list_train_together_habits() from public, anon;
revoke all on function public.list_train_together_partners() from public, anon;
grant execute on function public.set_train_together_waitlist(uuid, boolean) to authenticated;
grant execute on function public.train_together_waitlist_counts(uuid[]) to authenticated;
grant execute on function public.list_train_together_habits() to authenticated;
grant execute on function public.list_train_together_partners() to authenticated;
