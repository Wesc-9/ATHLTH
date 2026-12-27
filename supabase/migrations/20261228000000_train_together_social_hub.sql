-- Train Together as a social hub: audience, larger group sessions, "I'm ready",
-- direct invitations, "maybe" replies, pace groups and weekly series.
-- Existing app builds keep working: every new column has a compatible default.

alter table public.train_together_posts
  add column if not exists visibility text not null default 'public',
  add column if not exists audience_group_id uuid references public.community_groups(id) on delete set null,
  add column if not exists format text not null default 'partner',
  add column if not exists pace_groups jsonb,
  add column if not exists repeat_weekly boolean not null default false,
  add column if not exists series_id uuid;

alter table public.train_together_posts
  drop constraint if exists train_together_posts_visibility_check,
  drop constraint if exists train_together_posts_format_check,
  drop constraint if exists train_together_posts_pace_groups_check,
  drop constraint if exists train_together_posts_max_guests_check,
  drop constraint if exists train_together_posts_accepted_guests_check,
  drop constraint if exists train_together_posts_group_size_check;

alter table public.train_together_posts
  add constraint train_together_posts_visibility_check
    check (visibility in ('public','friends','club')),
  add constraint train_together_posts_format_check
    check (format in ('partner','group','event')),
  add constraint train_together_posts_pace_groups_check
    check (pace_groups is null or case
      when jsonb_typeof(pace_groups) = 'array'
        then jsonb_array_length(pace_groups) <= 6 and octet_length(pace_groups::text) <= 2000
      else false end),
  add constraint train_together_posts_max_guests_check check (max_guests between 1 and 199),
  add constraint train_together_posts_accepted_guests_check check (accepted_guests between 0 and 199),
  -- Only open group events may exceed the shared live lobby of 16 athletes.
  add constraint train_together_posts_group_size_check check (format = 'event' or max_guests <= 15);

create index if not exists train_together_posts_series_idx
  on public.train_together_posts(series_id, scheduled_start desc) where series_id is not null;

alter table public.train_together_requests
  add column if not exists pace_group text;
alter table public.train_together_requests
  drop constraint if exists train_together_requests_pace_group_check;
alter table public.train_together_requests
  add constraint train_together_requests_pace_group_check
  check (pace_group is null or char_length(pace_group) between 1 and 20);

-- ---------------------------------------------------------------- new tables

create table if not exists public.train_together_invites (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.train_together_posts(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  sender_display_name text not null check (char_length(btrim(sender_display_name)) between 1 and 100),
  sender_avatar_url text,
  message text check (message is null or char_length(message) <= 300),
  state text not null default 'pending' check (state in ('pending','accepted','declined','withdrawn')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  unique (post_id, recipient_id),
  check (sender_id <> recipient_id)
);
create index if not exists train_together_invites_recipient_idx
  on public.train_together_invites(recipient_id, state, created_at desc);
create index if not exists train_together_invites_sender_idx
  on public.train_together_invites(sender_id, created_at desc);

create table if not exists public.train_together_interest (
  post_id uuid not null references public.train_together_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.train_together_ready (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  sports text[] not null check (
    cardinality(sports) between 1 and 4
    and sports <@ array['running','walking','strength','custom']::text[]),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  area text not null check (char_length(btrim(area)) between 2 and 80),
  note text check (note is null or char_length(note) <= 140),
  audience text not null default 'friends' check (audience in ('friends','club','public')),
  adult_confirmed boolean not null default false,
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at and ends_at <= starts_at + interval '8 days'),
  check (audience <> 'public' or adult_confirmed)
);
create index if not exists train_together_ready_ends_idx on public.train_together_ready(ends_at);

create table if not exists public.train_together_adult_confirmations (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  confirmed_at timestamptz not null default now()
);

alter table public.train_together_adult_confirmations enable row level security;
alter table public.train_together_invites enable row level security;
alter table public.train_together_interest enable row level security;
alter table public.train_together_ready enable row level security;

revoke all on public.train_together_adult_confirmations from anon, authenticated;
grant select, insert, update on public.train_together_adult_confirmations to authenticated;
revoke all on public.train_together_invites from anon, authenticated;
revoke all on public.train_together_interest from anon, authenticated;
revoke all on public.train_together_ready from anon, authenticated;

-- Invitations and "maybe" replies are written through RPCs only.
grant select on public.train_together_invites to authenticated;
grant select on public.train_together_interest to authenticated;
grant select, insert, update, delete on public.train_together_ready to authenticated;

-- ---------------------------------------------------------------- helpers

create or replace function private.shares_community_group(other_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.community_group_members me
    join public.community_group_members them on them.group_id = me.group_id
    where me.user_id = (select auth.uid()) and them.user_id = other_user
  );
$$;

create or replace function private.can_discover_train_together(
  p_creator uuid, p_visibility text, p_group uuid
)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
    and not private.is_blocked(p_creator)
    and (
      p_visibility = 'public'
      or (p_visibility = 'friends' and private.are_friends(p_creator))
      or (p_visibility = 'club' and p_group is not null and exists (
            select 1 from public.community_group_members m
            where m.group_id = p_group and m.user_id = (select auth.uid())))
    );
$$;

create or replace function private.has_train_together_invite(p_post_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and exists (
    select 1 from public.train_together_invites i
    where i.post_id = p_post_id
      and i.recipient_id = (select auth.uid())
      and i.state in ('pending','accepted')
      and not private.is_blocked(i.sender_id)
  );
$$;

create or replace function private.mutual_friend_count(other_user uuid)
returns integer language sql stable security definer set search_path = '' as $$
  select count(*)::integer
  from public.profile_follows mine
  where mine.follower_id = (select auth.uid())
    and mine.following_id <> other_user
    and private.are_friends(mine.following_id)
    and exists (select 1 from public.profile_follows a
                where a.follower_id = mine.following_id and a.following_id = other_user)
    and exists (select 1 from public.profile_follows b
                where b.follower_id = other_user and b.following_id = mine.following_id);
$$;
revoke all on function private.mutual_friend_count(uuid) from public, anon, authenticated;

revoke all on function private.shares_community_group(uuid) from public, anon;
revoke all on function private.can_discover_train_together(uuid, text, uuid) from public, anon;
revoke all on function private.has_train_together_invite(uuid) from public, anon;
grant execute on function private.shares_community_group(uuid) to authenticated;
grant execute on function private.can_discover_train_together(uuid, text, uuid) to authenticated;
grant execute on function private.has_train_together_invite(uuid) to authenticated;

-- ---------------------------------------------------------------- policies

drop policy if exists train_together_posts_read on public.train_together_posts;
create policy train_together_posts_read
on public.train_together_posts for select
to authenticated
using (
  creator_id = (select auth.uid())
  or (
    status in ('open','full')
    and scheduled_start > now() - interval '2 hours'
    and private.can_discover_train_together(creator_id, visibility, audience_group_id)
  )
  or private.has_train_together_request(id)
  or private.has_train_together_invite(id)
);

drop policy if exists train_together_adult_own on public.train_together_adult_confirmations;
create policy train_together_adult_own
on public.train_together_adult_confirmations for all
to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

drop policy if exists train_together_invites_read on public.train_together_invites;
create policy train_together_invites_read
on public.train_together_invites for select
to authenticated
using (
  (recipient_id = (select auth.uid()) and not private.is_blocked(sender_id))
  -- The sender never learns that an invitation was declined.
  or (sender_id = (select auth.uid()) and state <> 'declined')
);

drop policy if exists train_together_interest_read on public.train_together_interest;
create policy train_together_interest_read
on public.train_together_interest for select
to authenticated
using (user_id = (select auth.uid()));

-- Other athletes read "ready" rows only through list_train_together_ready().
drop policy if exists train_together_ready_own on public.train_together_ready;
create policy train_together_ready_own
on public.train_together_ready for all
to authenticated
using (user_id = (select auth.uid()))
with check (
  user_id = (select auth.uid())
  and ends_at > now()
  and starts_at <= now() + interval '8 days'
);

create or replace function private.guard_train_together_audience()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.visibility <> 'club' then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if new.visibility = old.visibility
       and (new.audience_group_id is null
            or new.audience_group_id is not distinct from old.audience_group_id) then
      return new; -- unchanged, or the club was removed (then nobody else can discover it)
    end if;
  end if;
  if new.audience_group_id is null or not exists (
    select 1 from public.community_group_members m
    where m.group_id = new.audience_group_id and m.user_id = new.creator_id
  ) then
    raise exception 'Only a club member can share a workout with that club';
  end if;
  return new;
end $$;
revoke all on function private.guard_train_together_audience() from public, anon, authenticated;

drop trigger if exists train_together_posts_audience on public.train_together_posts;
create trigger train_together_posts_audience
before insert or update of visibility, audience_group_id on public.train_together_posts
for each row execute function private.guard_train_together_audience();

-- ---------------------------------------------------------------- inbox kind

do $$
declare
  definition text;
begin
  select pg_get_constraintdef(oid) into definition
  from pg_constraint
  where conname = 'social_inbox_events_kind_check'
    and conrelid = 'public.social_inbox_events'::regclass;
  if definition is not null and definition not like '%train_together_invite%' then
    alter table public.social_inbox_events drop constraint social_inbox_events_kind_check;
    execute format(
      'alter table public.social_inbox_events add constraint social_inbox_events_kind_check check ((%s) or kind = %L)',
      substring(definition from '^CHECK \((.*)\)$'),
      'train_together_invite'
    );
  end if;
end $$;

-- ---------------------------------------------------------------- publishing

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

-- ---------------------------------------------------------------- joining

-- Adds an accepted athlete to a workout. Callers have already validated the
-- post (locked), capacity and permission. Large group events have no shared
-- live lobby; everyone records their own workout.
create or replace function private.add_train_together_participant(
  p_post_id uuid, p_user uuid
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  post_row public.train_together_posts%rowtype;
  session_id uuid;
  v_name text;
  v_username text;
  v_avatar text;
  was_accepted boolean;
begin
  select * into post_row from public.train_together_posts where id = p_post_id for update;

  select
    coalesce(nullif(btrim(p.display_name), ''), nullif(btrim(p.username::text), ''), 'ATHLTH Athlete'),
    p.username::text,
    p.avatar_url
  into v_name, v_username, v_avatar
  from public.social_profile_cards as p
  where p.user_id = p_user;
  v_name := left(coalesce(v_name, 'ATHLTH Athlete'), 100);

  select exists (
    select 1 from public.train_together_requests r
    where r.post_id = p_post_id and r.requester_id = p_user and r.state = 'accepted'
  ) into was_accepted;

  insert into public.train_together_requests (
    post_id, requester_id, requester_display_name, requester_username,
    requester_avatar_url, message, state, created_at, responded_at, updated_at
  ) values (
    p_post_id, p_user, v_name,
    nullif(left(coalesce(v_username, ''), 100), ''),
    nullif(left(coalesce(v_avatar, ''), 2000), ''),
    null, 'accepted', now(), now(), now()
  )
  on conflict (post_id, requester_id)
  do update set
    requester_display_name = excluded.requester_display_name,
    requester_username = excluded.requester_username,
    requester_avatar_url = excluded.requester_avatar_url,
    state = 'accepted',
    responded_at = now(),
    updated_at = now();

  session_id := post_row.social_workout_session_id;

  if post_row.format <> 'event' then
    if session_id is null then
      session_id := gen_random_uuid();

      insert into public.social_workout_sessions (
        id, creator_id, title, workout_kind, status, started_at,
        ended_at, source_workout_id, created_at, updated_at,
        invite_payload, coordinated_start_at
      ) values (
        session_id, post_row.creator_id, post_row.title, post_row.workout_kind,
        'active', now(), null, post_row.source_planned_session_id, now(), now(),
        post_row.workout_payload, null
      );

      update public.train_together_posts
      set social_workout_session_id = session_id, updated_at = now()
      where id = p_post_id;

      insert into public.social_workout_participants (
        id, session_id, user_id, invited_by, state,
        display_name_snapshot, username_snapshot, invited_at, responded_at
      ) values (
        gen_random_uuid(), session_id, post_row.creator_id, post_row.creator_id, 'creator',
        post_row.creator_display_name, post_row.creator_username, now(), now()
      );
    end if;

    insert into public.social_workout_participants (
      id, session_id, user_id, invited_by, state,
      display_name_snapshot, username_snapshot, invited_at, responded_at
    ) values (
      gen_random_uuid(), session_id, p_user, post_row.creator_id, 'accepted',
      v_name, nullif(left(coalesce(v_username, ''), 100), ''), now(), now()
    )
    on conflict on constraint social_workout_participants_session_id_user_id_key
    do update set state = 'accepted', responded_at = now()
    where social_workout_participants.state in ('invited','declined');
  end if;

  if not was_accepted then
    update public.train_together_posts
    set
      accepted_guests = accepted_guests + 1,
      status = case when accepted_guests + 1 >= max_guests then 'full' else 'open' end,
      updated_at = now()
    where id = p_post_id;
  end if;

  delete from public.train_together_interest i
  where i.post_id = p_post_id and i.user_id = p_user;

  -- "I'm ready" ends once a workout has been agreed inside that window.
  delete from public.train_together_ready r
  where r.user_id = p_user
    and post_row.scheduled_start between r.starts_at - interval '1 hour' and r.ends_at;

  return session_id;
end;
$$;
revoke all on function private.add_train_together_participant(uuid, uuid) from public, anon, authenticated;

create or replace function public.join_train_together_open(p_post_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  post_row public.train_together_posts%rowtype;
  session_id uuid;
  actor_name text;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  select * into post_row
  from public.train_together_posts
  where id = p_post_id
  for update;

  if post_row.id is not null and exists (
       select 1 from public.train_together_requests r
       where r.post_id = post_row.id and r.requester_id = actor and r.state = 'accepted'
     ) then
    return post_row.social_workout_session_id;
  end if;

  if post_row.id is null
     or post_row.creator_id = actor
     or post_row.join_policy <> 'open'
     or post_row.status <> 'open'
     or post_row.scheduled_start <= now()
     or post_row.accepted_guests >= post_row.max_guests
     or private.is_blocked(post_row.creator_id)
     or not (
       private.can_discover_train_together(post_row.creator_id, post_row.visibility, post_row.audience_group_id)
       or private.has_train_together_invite(post_row.id)
     ) then
    raise exception 'This Train Together workout is not available';
  end if;

  session_id := private.add_train_together_participant(post_row.id, actor);

  select r.requester_display_name into actor_name
  from public.train_together_requests r
  where r.post_id = post_row.id and r.requester_id = actor;

  insert into public.social_inbox_events (
    recipient_id, actor_id, kind, title, message, entity_type, entity_id
  ) values (
    post_row.creator_id,
    actor,
    'train_together_request_accepted',
    'New Train Together participant',
    coalesce(actor_name, 'ATHLTH Athlete') || ' joined ' || post_row.title || '.',
    case when session_id is null then 'train_together_post' else 'workout_session' end,
    coalesce(session_id, post_row.id)
  );

  return session_id;
end;
$$;

create or replace function public.request_train_together_join(p_post_id uuid, p_message text default null)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  post_row public.train_together_posts%rowtype;
  request_id uuid;
  v_name text;
  v_username text;
  v_avatar text;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  select * into post_row
  from public.train_together_posts
  where id = p_post_id
  for update;

  select r.id into request_id
  from public.train_together_requests r
  where r.post_id = p_post_id and r.requester_id = actor and r.state = 'accepted';
  if request_id is not null then
    return request_id;
  end if;

  if post_row.id is null
     or post_row.status <> 'open'
     or post_row.scheduled_start <= now()
     or post_row.creator_id = actor
     or post_row.accepted_guests >= post_row.max_guests
     or private.is_blocked(post_row.creator_id)
     or not (
       private.can_discover_train_together(post_row.creator_id, post_row.visibility, post_row.audience_group_id)
       or private.has_train_together_invite(post_row.id)
     ) then
    raise exception 'This Train Together workout is not available';
  end if;

  select
    coalesce(nullif(btrim(p.display_name), ''), nullif(btrim(p.username::text), ''), 'ATHLTH Athlete'),
    p.username::text,
    p.avatar_url
  into v_name, v_username, v_avatar
  from public.social_profile_cards as p
  where p.user_id = actor;
  v_name := coalesce(v_name, 'ATHLTH Athlete');

  insert into public.train_together_requests (
    post_id, requester_id, requester_display_name, requester_username,
    requester_avatar_url, message, state, created_at, responded_at, updated_at
  ) values (
    post_row.id, actor, left(v_name, 100),
    nullif(left(coalesce(v_username, ''), 100), ''),
    nullif(left(coalesce(v_avatar, ''), 2000), ''),
    nullif(left(btrim(coalesce(p_message, '')), 500), ''),
    'pending', now(), null, now()
  )
  on conflict (post_id, requester_id)
  do update set
    requester_display_name = excluded.requester_display_name,
    requester_username = excluded.requester_username,
    requester_avatar_url = excluded.requester_avatar_url,
    message = excluded.message,
    state = 'pending',
    created_at = now(),
    responded_at = null,
    updated_at = now()
  returning id into request_id;

  delete from public.train_together_interest i
  where i.post_id = post_row.id and i.user_id = actor;

  insert into public.social_inbox_events (
    recipient_id, actor_id, kind, title, message, entity_type, entity_id
  ) values (
    post_row.creator_id,
    actor,
    'train_together_request',
    'Train Together request',
    v_name || ' wants to join ' || post_row.title || '.',
    'train_together_request',
    request_id
  );

  return request_id;
end;
$$;

create or replace function public.respond_train_together_request(p_request_id uuid, p_action text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  request_row public.train_together_requests%rowtype;
  post_row public.train_together_posts%rowtype;
  session_id uuid;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  if p_action not in ('accept','decline') then
    raise exception 'Invalid Train Together response';
  end if;

  select * into request_row
  from public.train_together_requests
  where id = p_request_id
  for update;

  if request_row.id is null or request_row.state <> 'pending' then
    raise exception 'Train Together request is not pending';
  end if;

  select * into post_row
  from public.train_together_posts
  where id = request_row.post_id
  for update;

  if post_row.creator_id <> actor then
    raise exception 'Only the workout creator can respond';
  end if;

  if p_action = 'decline' then
    update public.train_together_requests
    set state='declined', responded_at=now(), updated_at=now()
    where id=request_row.id;

    insert into public.social_inbox_events (
      recipient_id, actor_id, kind, title, message, entity_type, entity_id
    ) values (
      request_row.requester_id,
      actor,
      'train_together_request_declined',
      'Train Together request declined',
      post_row.creator_display_name || ' declined your request for ' || post_row.title || '.',
      'train_together_post',
      post_row.id
    );

    return null;
  end if;

  if post_row.status <> 'open'
     or post_row.scheduled_start <= now()
     or post_row.accepted_guests >= post_row.max_guests then
    raise exception 'This Train Together workout is full or no longer available';
  end if;

  session_id := private.add_train_together_participant(post_row.id, request_row.requester_id);

  insert into public.social_inbox_events (
    recipient_id, actor_id, kind, title, message, entity_type, entity_id
  ) values (
    request_row.requester_id,
    actor,
    'train_together_request_accepted',
    'You are in',
    post_row.creator_display_name || ' accepted your request for ' || post_row.title || '.',
    case when session_id is null then 'train_together_post' else 'workout_session' end,
    coalesce(session_id, post_row.id)
  );

  return session_id;
end;
$$;

-- An invited athlete may add themself (and the host row) once they have
-- accepted, exactly like an open registration.
create or replace function private.guard_social_workout_participant()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  creator uuid;
  scheduled_start timestamptz;
  marketplace_accept boolean := false;
begin
  select s.creator_id, s.coordinated_start_at
    into creator, scheduled_start
  from public.social_workout_sessions s
  where s.id = coalesce(new.session_id, old.session_id);

  if creator is null then
    raise exception 'Workout session not found';
  end if;

  if tg_op = 'INSERT' then
    if actor <> creator or new.invited_by <> actor then
      -- A signed-in guest may add only themselves and the creator as part of
      -- an already-authorized Train Together registration. The RPC creates the
      -- accepted request and links the session before inserting.
      -- Unrelated invitations still require the session creator.
      select exists (
        select 1
        from public.train_together_posts p
        join public.train_together_requests r on r.post_id = p.id
        where p.social_workout_session_id = new.session_id
          and p.creator_id = creator
          and (p.join_policy = 'open' or exists (
                select 1 from public.train_together_invites i
                where i.post_id = p.id and i.recipient_id = actor and i.state = 'accepted'))
          and p.status = 'open'
          and p.scheduled_start > now()
          and r.requester_id = actor
          and r.state = 'accepted'
          and not private.is_blocked(creator)
      ) into marketplace_accept;

      if not coalesce(marketplace_accept, false)
         or new.invited_by is distinct from creator
         or not (
           (new.user_id = creator and new.state = 'creator') or
           (new.user_id = actor and new.state = 'accepted')
         ) then
        raise exception 'Only the workout creator can add participants';
      end if;

      if new.user_id = actor then
        new.responded_at := coalesce(new.responded_at, now());
      end if;
      return new;
    end if;

    if new.user_id = creator then
      if new.state <> 'creator' then
        raise exception 'Workout creator must use creator state';
      end if;
      return new;
    end if;

    select exists (
      select 1
      from public.train_together_posts p
      join public.train_together_requests r
        on r.post_id = p.id
      where p.social_workout_session_id = new.session_id
        and p.creator_id = creator
        and r.requester_id = new.user_id
        and r.state = 'accepted'
    ) into marketplace_accept;

    if marketplace_accept and new.state = 'accepted' then
      new.responded_at := coalesce(new.responded_at, now());
      return new;
    end if;

    if new.state <> 'invited' then
      raise exception 'New workout participants must start as invited';
    end if;

    if not private.are_friends(new.user_id) then
      raise exception 'Workout participants must already be friends';
    end if;

    if private.is_blocked(new.user_id) then
      raise exception 'Workout invitation is not available for this user';
    end if;

    return new;
  end if;

  if new.id <> old.id
     or new.session_id <> old.session_id
     or new.user_id <> old.user_id
     or new.invited_by <> old.invited_by
     or new.invited_at <> old.invited_at
     or new.display_name_snapshot <> old.display_name_snapshot
     or new.username_snapshot is distinct from old.username_snapshot then
    raise exception 'Workout participant identity fields are immutable';
  end if;

  if actor = creator and actor <> old.user_id then
    if old.state in ('invited','accepted')
       and new.state = 'declined'
       and old.workout_started_at is null
       and old.launch_failed_at is null
       and new.ready_at is not distinct from old.ready_at
       and new.capture_device is not distinct from old.capture_device
       and new.workout_started_at is not distinct from old.workout_started_at
       and new.workout_finished_at is not distinct from old.workout_finished_at
       and new.launch_failed_at is not distinct from old.launch_failed_at then
      new.responded_at := now();
      return new;
    end if;
    -- The host accepts a join request from someone who was invited before,
    -- or who left and asked to come back.
    if old.state in ('invited','declined')
       and new.state = 'accepted'
       and old.workout_started_at is null
       and exists (
         select 1 from public.train_together_posts p
         join public.train_together_requests r on r.post_id = p.id
         where p.social_workout_session_id = new.session_id
           and r.requester_id = new.user_id and r.state = 'accepted') then
      new.responded_at := now();
      return new;
    end if;
    raise exception 'Creator can only withdraw participants before they start';
  end if;

  if actor <> old.user_id then
    raise exception 'Participants can only update their own workout state';
  end if;

  if new.state <> old.state then
    if old.state = 'invited'
       and new.state in ('accepted','declined') then
      if new.ready_at is distinct from old.ready_at
         or new.capture_device is distinct from old.capture_device
         or new.workout_started_at is distinct from old.workout_started_at
         or new.workout_finished_at is distinct from old.workout_finished_at
         or new.launch_failed_at is distinct from old.launch_failed_at then
        raise exception 'Accept or decline the invitation before changing workout readiness';
      end if;
      new.responded_at := now();
      return new;
    end if;

    if old.state = 'accepted'
       and new.state = 'declined'
       and old.workout_started_at is null
       and old.launch_failed_at is null then
      new.responded_at := now();
      return new;
    end if;

    -- Re-joining a Train Together workout after having left it.
    if old.state = 'declined'
       and new.state = 'accepted'
       and old.workout_started_at is null
       and exists (
         select 1 from public.train_together_posts p
         join public.train_together_requests r on r.post_id = p.id
         where p.social_workout_session_id = new.session_id
           and r.requester_id = new.user_id and r.state = 'accepted') then
      new.responded_at := now();
      return new;
    end if;

    raise exception 'Invalid workout invitation transition';
  end if;

  if old.state not in ('creator','accepted') then
    raise exception 'Only accepted participants can update workout readiness';
  end if;

  if new.responded_at is distinct from old.responded_at then
    raise exception 'Workout response timestamp is immutable';
  end if;

  if new.ready_at is not null and new.capture_device is null then
    raise exception 'A ready participant must choose a workout device';
  end if;

  if old.workout_started_at is not null
     and new.capture_device is distinct from old.capture_device then
    raise exception 'Workout device cannot change after the workout starts';
  end if;

  if new.workout_started_at is not null then
    if new.ready_at is null then
      raise exception 'Participant must be ready before starting';
    end if;
    if scheduled_start is null then
      raise exception 'Shared workout has not been started by the creator';
    end if;
    if new.launch_failed_at is not null then
      raise exception 'A failed launch cannot also be marked started';
    end if;
  end if;

  if new.launch_failed_at is not null then
    if new.ready_at is null then
      raise exception 'Participant must be ready before a launch can fail';
    end if;
    if new.workout_started_at is not null then
      raise exception 'A started workout cannot be marked as launch failed';
    end if;
  end if;

  if new.workout_finished_at is not null
     and new.workout_started_at is null then
    raise exception 'Workout cannot finish before it starts';
  end if;

  return new;
end;
$$;
revoke all on function private.guard_social_workout_participant() from public, anon, authenticated;

-- ---------------------------------------------------------------- leaving

create or replace function public.leave_train_together(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  post_row public.train_together_posts%rowtype;
  request_row public.train_together_requests%rowtype;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  select * into post_row from public.train_together_posts where id = p_post_id for update;
  select * into request_row from public.train_together_requests
  where post_id = p_post_id and requester_id = actor for update;

  if request_row.id is null or request_row.state not in ('pending','accepted') then
    raise exception 'You are not part of this workout';
  end if;

  if request_row.state = 'accepted' and post_row.social_workout_session_id is not null then
    -- The participant trigger updates the request and the counters.
    update public.social_workout_participants
    set state = 'declined'
    where session_id = post_row.social_workout_session_id
      and user_id = actor and state = 'accepted';
  end if;

  update public.train_together_requests
  set state = 'withdrawn', responded_at = now(), updated_at = now()
  where id = request_row.id and state in ('pending','accepted');

  -- Without a shared lobby row the counter is not handled by the trigger.
  if found and request_row.state = 'accepted' then
    update public.train_together_posts
    set accepted_guests = greatest(accepted_guests - 1, 0),
        status = case when status = 'full' and scheduled_start > now() then 'open' else status end,
        updated_at = now()
    where id = p_post_id;
  end if;

  update public.train_together_invites
  set state = 'declined', responded_at = now()
  where post_id = p_post_id and recipient_id = actor and state = 'accepted';
end;
$$;

-- ---------------------------------------------------------------- maybe / pace

create or replace function public.set_train_together_maybe(p_post_id uuid, p_maybe boolean)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  post_row public.train_together_posts%rowtype;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  if not coalesce(p_maybe, false) then
    delete from public.train_together_interest where post_id = p_post_id and user_id = actor;
    return;
  end if;

  select * into post_row from public.train_together_posts where id = p_post_id;
  if post_row.id is null
     or post_row.creator_id = actor
     or post_row.status not in ('open','full')
     or post_row.scheduled_start <= now()
     or not (
       private.can_discover_train_together(post_row.creator_id, post_row.visibility, post_row.audience_group_id)
       or private.has_train_together_invite(post_row.id)
       or private.has_train_together_request(post_row.id)
     ) then
    raise exception 'This Train Together workout is not available';
  end if;

  insert into public.train_together_interest (post_id, user_id)
  values (p_post_id, actor)
  on conflict (post_id, user_id) do nothing;
end;
$$;

create or replace function public.set_train_together_pace_group(p_post_id uuid, p_group text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := (select auth.uid());
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  if p_group is not null and not exists (
    select 1 from public.train_together_posts p,
      lateral jsonb_array_elements(coalesce(p.pace_groups, '[]'::jsonb)) g
    where p.id = p_post_id and g ->> 'id' = p_group
  ) then
    raise exception 'Unknown pace group';
  end if;

  update public.train_together_requests
  set pace_group = p_group, updated_at = now()
  where post_id = p_post_id and requester_id = actor and state = 'accepted';
  if not found then
    raise exception 'Join the workout before choosing a pace group';
  end if;
end;
$$;

-- ---------------------------------------------------------------- invitations

create or replace function public.send_train_together_invite(
  p_post_id uuid, p_recipient_id uuid, p_message text default null
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  post_row public.train_together_posts%rowtype;
  is_friend boolean;
  is_club boolean;
  is_ready boolean;
  invite_id uuid;
  invite_state text;
  v_name text;
  v_avatar text;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;

  select * into post_row from public.train_together_posts where id = p_post_id for share;
  if post_row.id is null
     or post_row.creator_id <> actor
     or post_row.status <> 'open'
     or post_row.scheduled_start <= now() then
    raise exception 'This Train Together workout is not available';
  end if;

  if p_recipient_id is null or p_recipient_id = actor or private.is_blocked(p_recipient_id)
     or not exists (select 1 from public.profiles where id = p_recipient_id) then
    raise exception 'This athlete cannot be invited';
  end if;

  is_friend := private.are_friends(p_recipient_id);
  is_club := private.shares_community_group(p_recipient_id);
  is_ready := exists (
    select 1 from public.train_together_ready r
    where r.user_id = p_recipient_id and r.ends_at > now()
      and (r.audience = 'public'
           or (r.audience = 'club' and (is_friend or is_club))
           or (r.audience = 'friends' and is_friend))
  );
  if not (is_friend or is_club or is_ready) then
    raise exception 'This athlete cannot be invited';
  end if;

  select i.id, i.state into invite_id, invite_state
  from public.train_together_invites i
  where i.post_id = p_post_id and i.recipient_id = p_recipient_id;
  -- Never notify twice, and never reveal that an invitation was declined.
  if invite_id is not null and invite_state in ('pending','accepted','declined') then
    return invite_id;
  end if;

  if (select count(*) from public.train_together_invites i
      where i.sender_id = actor and i.created_at > now() - interval '24 hours') >= 40 then
    raise exception 'Too many invitations today';
  end if;

  select
    coalesce(nullif(btrim(p.display_name), ''), nullif(btrim(p.username::text), ''), 'ATHLTH Athlete'),
    p.avatar_url
  into v_name, v_avatar
  from public.social_profile_cards as p
  where p.user_id = actor;
  v_name := left(coalesce(v_name, 'ATHLTH Athlete'), 100);

  insert into public.train_together_invites (
    post_id, sender_id, recipient_id, sender_display_name, sender_avatar_url, message
  ) values (
    p_post_id, actor, p_recipient_id, v_name,
    nullif(left(coalesce(v_avatar, ''), 2000), ''),
    -- Strangers receive the workout only, never free text.
    case when is_friend or is_club
      then nullif(left(btrim(coalesce(p_message, '')), 300), '') end
  )
  on conflict (post_id, recipient_id)
  do update set state = 'pending', message = excluded.message, created_at = now(), responded_at = null
  returning id into invite_id;

  insert into public.social_inbox_events (
    recipient_id, actor_id, kind, title, message, entity_type, entity_id
  ) values (
    p_recipient_id,
    actor,
    'train_together_invite',
    'Train Together invitation',
    case when is_friend or is_club
      then v_name || ' invited you to ' || post_row.title || '.'
      else v_name || ' invited you to a workout.' end,
    'train_together_post',
    post_row.id
  );

  return invite_id;
end;
$$;

create or replace function public.respond_train_together_invite(p_invite_id uuid, p_action text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := (select auth.uid());
  invite_row public.train_together_invites%rowtype;
  post_row public.train_together_posts%rowtype;
  session_id uuid;
  actor_name text;
begin
  if actor is null then
    raise exception 'Authentication required';
  end if;
  if p_action not in ('accept','decline') then
    raise exception 'Invalid Train Together response';
  end if;

  select * into invite_row from public.train_together_invites where id = p_invite_id for update;
  if invite_row.id is null or invite_row.recipient_id <> actor or invite_row.state <> 'pending' then
    raise exception 'This invitation is no longer available';
  end if;

  if p_action = 'decline' then
    update public.train_together_invites
    set state = 'declined', responded_at = now()
    where id = invite_row.id;
    return null;
  end if;

  select * into post_row from public.train_together_posts where id = invite_row.post_id for update;
  if post_row.id is null
     or post_row.status <> 'open'
     or post_row.scheduled_start <= now()
     or post_row.accepted_guests >= post_row.max_guests
     or private.is_blocked(post_row.creator_id) then
    raise exception 'This Train Together workout is full or no longer available';
  end if;

  update public.train_together_invites
  set state = 'accepted', responded_at = now()
  where id = invite_row.id;

  session_id := private.add_train_together_participant(post_row.id, actor);

  select r.requester_display_name into actor_name
  from public.train_together_requests r
  where r.post_id = post_row.id and r.requester_id = actor;

  insert into public.social_inbox_events (
    recipient_id, actor_id, kind, title, message, entity_type, entity_id
  ) values (
    post_row.creator_id,
    actor,
    'train_together_request_accepted',
    'New Train Together participant',
    coalesce(actor_name, 'ATHLTH Athlete') || ' joined ' || post_row.title || '.',
    case when session_id is null then 'train_together_post' else 'workout_session' end,
    coalesce(session_id, post_row.id)
  );

  return session_id;
end;
$$;

create or replace function public.withdraw_train_together_invite(p_invite_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  update public.train_together_invites
  set state = 'withdrawn', responded_at = now()
  where id = p_invite_id and sender_id = (select auth.uid()) and state = 'pending';
  if not found then
    raise exception 'This invitation is no longer available';
  end if;
end;
$$;

-- ---------------------------------------------------------------- reading

create or replace function public.list_train_together_ready()
returns table (
  user_id uuid, display_name text, username text, avatar_url text, relation text,
  sports text[], starts_at timestamptz, ends_at timestamptz, area text, note text,
  mutual_count integer
)
language sql
stable
security definer
set search_path = ''
as $$
  with visible as (
    select r.*,
      private.are_friends(r.user_id) as is_friend,
      private.shares_community_group(r.user_id) as is_club
    from public.train_together_ready r
    where (select auth.uid()) is not null
      and r.user_id <> (select auth.uid())
      and r.ends_at > now()
      and not private.is_blocked(r.user_id)
  )
  select
    v.user_id,
    coalesce(nullif(btrim(c.display_name), ''), c.username::text, 'ATHLTH Athlete'),
    c.username::text,
    c.avatar_url,
    case when v.is_friend then 'friend' when v.is_club then 'club' else 'public' end,
    v.sports,
    v.starts_at,
    v.ends_at,
    v.area,
    case when v.is_friend or v.is_club then v.note end,
    case when v.is_friend then 0 else private.mutual_friend_count(v.user_id) end
  from visible v
  join public.social_profile_cards c on c.user_id = v.user_id
  where v.audience = 'public'
     or (v.audience = 'club' and (v.is_friend or v.is_club))
     or (v.audience = 'friends' and v.is_friend)
  order by v.is_friend desc, v.is_club desc, v.starts_at
  limit 100;
$$;

create or replace function public.train_together_roster(p_post_ids uuid[])
returns table (
  post_id uuid, host_relation text, host_mutual_count integer,
  friend_count integer, friends jsonb, maybe_count integer,
  pace_counts jsonb, participants jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  with visible as (
    select p.id, p.creator_id
    from public.train_together_posts p
    where (select auth.uid()) is not null
      and p.id = any(p_post_ids[1:200])
      and (p.creator_id = (select auth.uid())
           or private.has_train_together_request(p.id)
           or private.has_train_together_invite(p.id)
           or private.can_discover_train_together(p.creator_id, p.visibility, p.audience_group_id))
  ), accepted as (
    select r.post_id, r.requester_id, r.requester_display_name, r.requester_avatar_url, r.pace_group,
      private.are_friends(r.requester_id) as is_friend
    from public.train_together_requests r
    join visible v on v.id = r.post_id
    where r.state = 'accepted' and not private.is_blocked(r.requester_id)
  )
  select
    v.id,
    case when v.creator_id = (select auth.uid()) then 'self'
         when private.are_friends(v.creator_id) then 'friend'
         when private.shares_community_group(v.creator_id) then 'club'
         else 'public' end,
    case when v.creator_id = (select auth.uid()) or private.are_friends(v.creator_id) then 0
         else private.mutual_friend_count(v.creator_id) end,
    (select count(*)::integer from accepted a where a.post_id = v.id and a.is_friend),
    coalesce((select jsonb_agg(to_jsonb(f)) from (
        select a.requester_id as user_id, a.requester_display_name as name,
               a.requester_avatar_url as avatar_url, a.pace_group
        from accepted a where a.post_id = v.id and a.is_friend
        order by a.requester_display_name limit 5) f), '[]'::jsonb),
    (select count(*)::integer from public.train_together_interest i where i.post_id = v.id),
    coalesce((select jsonb_object_agg(g.pace_group, g.total) from (
        select a.pace_group, count(*) as total from accepted a
        where a.post_id = v.id and a.pace_group is not null group by a.pace_group) g), '{}'::jsonb),
    -- Full names are for the host and the people who are going.
    case when v.creator_id = (select auth.uid())
           or exists (select 1 from accepted a where a.post_id = v.id and a.requester_id = (select auth.uid()))
      then coalesce((select jsonb_agg(to_jsonb(x)) from (
          select a.requester_id as user_id, a.requester_display_name as name,
                 a.requester_avatar_url as avatar_url, a.pace_group
          from accepted a where a.post_id = v.id
          order by a.requester_display_name limit 200) x), '[]'::jsonb)
      else '[]'::jsonb end
  from visible v;
$$;

revoke all on function public.leave_train_together(uuid) from public, anon;
revoke all on function public.set_train_together_maybe(uuid, boolean) from public, anon;
revoke all on function public.set_train_together_pace_group(uuid, text) from public, anon;
revoke all on function public.send_train_together_invite(uuid, uuid, text) from public, anon;
revoke all on function public.respond_train_together_invite(uuid, text) from public, anon;
revoke all on function public.withdraw_train_together_invite(uuid) from public, anon;
revoke all on function public.list_train_together_ready() from public, anon;
revoke all on function public.train_together_roster(uuid[]) from public, anon;
grant execute on function public.leave_train_together(uuid) to authenticated;
grant execute on function public.set_train_together_maybe(uuid, boolean) to authenticated;
grant execute on function public.set_train_together_pace_group(uuid, text) to authenticated;
grant execute on function public.send_train_together_invite(uuid, uuid, text) to authenticated;
grant execute on function public.respond_train_together_invite(uuid, text) to authenticated;
grant execute on function public.withdraw_train_together_invite(uuid) to authenticated;
grant execute on function public.list_train_together_ready() to authenticated;
grant execute on function public.train_together_roster(uuid[]) to authenticated;

-- ---------------------------------------------------------------- weekly series

create or replace function private.roll_train_together_series()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.train_together_posts%rowtype;
  next_start timestamptz;
  new_id uuid;
  made integer := 0;
  still_member boolean;
begin
  for s in
    select latest.* from (
      select distinct on (p.series_id) p.*
      from public.train_together_posts p
      where p.series_id is not null
      order by p.series_id, p.scheduled_start desc
    ) latest
    where latest.repeat_weekly
      and latest.scheduled_start <= now()
      and latest.scheduled_start > now() - interval '60 days'
  loop
    next_start := s.scheduled_start;
    loop
      next_start := ((next_start at time zone 'Europe/Oslo') + interval '7 days') at time zone 'Europe/Oslo';
      exit when next_start > now() + interval '15 minutes';
    end loop;
    still_member := exists (
      select 1 from public.community_group_members m
      where m.group_id = s.audience_group_id and m.user_id = s.creator_id);
    begin
      new_id := gen_random_uuid();
      insert into public.train_together_posts (
        id, creator_id, creator_display_name, creator_username, creator_avatar_url,
        title, workout_kind, scheduled_start, duration_minutes, distance_kilometers,
        level, broad_area, note, max_guests, accepted_guests, status,
        participation_mode, join_policy, workout_payload, source_planned_session_id,
        visibility, audience_group_id, format, pace_groups, repeat_weekly, series_id
      ) values (
        new_id, s.creator_id, s.creator_display_name, s.creator_username, s.creator_avatar_url,
        s.title, s.workout_kind, next_start, s.duration_minutes, s.distance_kilometers,
        s.level, s.broad_area, s.note, s.max_guests, 0, 'open',
        s.participation_mode, s.join_policy, s.workout_payload, s.source_planned_session_id,
        case when s.visibility = 'club' and not still_member then 'friends' else s.visibility end,
        case when s.visibility = 'club' and still_member then s.audience_group_id end,
        s.format, s.pace_groups, true, s.series_id
      );
      insert into public.train_together_post_meetups (
        post_id, creator_id, meeting_name, meeting_address,
        meeting_latitude, meeting_longitude, meeting_details
      )
      select new_id, m.creator_id, m.meeting_name, m.meeting_address,
        m.meeting_latitude, m.meeting_longitude, m.meeting_details
      from public.train_together_post_meetups m where m.post_id = s.id;
      made := made + 1;
    exception when others then
      raise warning 'Train Together series % was not repeated: %', s.series_id, sqlerrm;
    end;
  end loop;

  delete from public.train_together_ready where ends_at < now() - interval '1 day';
  return made;
end;
$$;
revoke all on function private.roll_train_together_series() from public, anon, authenticated;

select cron.schedule(
  'athlth-train-together-series', '17 * * * *',
  'select private.roll_train_together_series()'
);
