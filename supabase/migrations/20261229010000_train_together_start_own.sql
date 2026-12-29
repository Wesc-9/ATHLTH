-- Train Together "hver for seg" (remote): either athlete can start their own
-- recording first and the other one joins whenever they like, also after the
-- first athlete has finished the same day. The organizer stays the session
-- creator. Additive: earlier app versions keep their own start flow.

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
    -- "Hver for seg": the other athlete may open the room before the organizer.
    -- The marker is only set inside public.start_remote_shared_workout, which has
    -- already checked the caller and the approved draft. Only the organizer row
    -- and the caller's own row can be added this way.
    if actor <> creator
       and current_setting('athlth.shared_start_session', true) = new.session_id::text
       and new.invited_by = creator
       and ((new.user_id = creator and new.state = 'creator')
            or (new.user_id = actor and new.state = 'accepted'))
       and exists (
         select 1 from public.social_workout_sessions s
         join public.social_workout_draft_lobbies d
           on d.source_workout_id::text = lower(s.invite_payload #>> '{workout,id}')
         where s.id = new.session_id and d.owner_id = creator and d.partner_id = actor
       ) then
      if new.user_id = actor then
        new.responded_at := coalesce(new.responded_at, now());
      end if;
      return new;
    end if;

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

create function public.start_remote_shared_workout(p_source uuid, p_payload jsonb)
returns uuid language plpgsql security definer set search_path = '' as $start$
declare
  caller uuid := auth.uid();
  other uuid;
  d public.social_workout_draft_lobbies%rowtype;
  s public.social_workout_sessions%rowtype;
  mine public.social_workout_participants%rowtype;
  snapshot jsonb;
  result_id uuid;
  caller_name text;
begin
  if caller is null then raise exception 'Sign in required' using errcode = '42501'; end if;
  -- Same lock as the organizer's own lobby, so only one room can be opened.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_source::text, 73951));
  select * into d from public.social_workout_draft_lobbies
    where source_workout_id = p_source for share;
  if not found or (caller <> d.owner_id and caller <> d.partner_id) then
    raise exception 'Approved shared workout unavailable' using errcode = '42501';
  end if;
  other := case when caller = d.owner_id then d.partner_id else d.owner_id end;
  if d.participation_mode is distinct from 'remote'
     or d.cancelled_at is not null or d.proposed_start is not null
     or d.owner_approved_revision is distinct from d.revision
     or d.partner_approved_revision is distinct from d.revision
     or public.social_workout_pace_gate(p_source) <> 'ready'
     or private.is_blocked(other) or not private.are_friends(other)
  then raise exception 'Approved shared workout unavailable' using errcode = '42501'; end if;
  snapshot := d.workout_snapshot::jsonb;
  if (snapshot ->> 'id')::uuid is distinct from p_source
     or (p_payload #>> '{workout,id}')::uuid is distinct from p_source
     or p_payload ->> 'participationMode' is distinct from d.participation_mode
     or snapshot ->> 'title' is null or snapshot ->> 'kind' is null
  then raise exception 'Invalid shared workout payload'; end if;
  -- The invited athlete must have accepted, exactly as the recording guard requires.
  if caller = d.partner_id and (
       select case when pg_catalog.pg_input_is_valid(m.attachment_payload, 'jsonb')
              then m.attachment_payload::jsonb ->> 'decision' end
       from public.direct_messages m
       where m.attachment_kind = 'workout' and m.share_version = 3
         and m.source_object_id = d.source_workout_id and m.source_owner_id = d.owner_id
         and m.sender_id = d.partner_id and m.recipient_id = d.owner_id and m.deleted_at is null
       order by m.created_at desc, m.id desc limit 1
     ) is distinct from 'accepted'
  then raise exception 'Accept the shared workout before starting' using errcode = '42501'; end if;

  select coalesce(p.display_name, p.username::text) into caller_name
    from public.social_profile_cards p where p.user_id = caller;

  select * into s from public.social_workout_sessions x
    where x.creator_id = d.owner_id and x.status in ('active', 'completed')
      and lower(x.invite_payload #>> '{workout,id}') = p_source::text
    order by x.created_at desc limit 1
    for update;
  if found then
    select * into mine from public.social_workout_participants
      where session_id = s.id and user_id = caller;
    if s.status = 'active' then
      -- The room is already open; pressing start also joins it.
      if mine.state = 'declined' then
        raise exception 'Approved shared workout unavailable' using errcode = '42501';
      end if;
      if mine.state = 'invited' then
        update public.social_workout_participants set state = 'accepted' where id = mine.id;
      end if;
      return s.id;
    end if;
    -- The first athlete has finished. Let the second one record in the same room
    -- the same day, so the two results can be compared.
    if mine.id is not null and mine.state <> 'declined'
       and mine.workout_started_at is null and mine.launch_failed_at is null
       and s.ended_at > pg_catalog.now() - interval '12 hours'
       and s.coordinated_start_at is not null then
      update public.social_workout_sessions
        set status = 'active', workout_phase = 'active', ended_at = null,
            invite_payload = invite_payload || '{"startIndependently": true}'::jsonb,
            updated_at = pg_catalog.now()
        where id = s.id;
      if mine.state = 'invited' then
        update public.social_workout_participants set state = 'accepted' where id = mine.id;
      end if;
      perform private.notify_workout_room(p_source, caller, 'Shared workout updated',
        coalesce(caller_name, 'Your training partner') || ' is starting the shared workout too.');
      return s.id;
    end if;
    if mine.workout_started_at is not null then
      raise exception 'You have already recorded this shared workout' using errcode = '23505';
    end if;
  end if;

  result_id := pg_catalog.gen_random_uuid();
  -- The start gate is open from the beginning; each athlete still has to press
  -- their own start before anything is recorded.
  insert into public.social_workout_sessions(
    id, creator_id, title, workout_kind, status, started_at, coordinated_start_at, invite_payload)
  values (result_id, d.owner_id, snapshot ->> 'title', snapshot ->> 'kind', 'active',
    pg_catalog.now(), pg_catalog.now(),
    p_payload || pg_catalog.jsonb_build_object('workout', snapshot,
      'participationMode', d.participation_mode, 'maxParticipants', 2, 'startIndependently', true));

  perform pg_catalog.set_config('athlth.shared_start_session', result_id::text, true);
  insert into public.social_workout_participants(
    session_id, user_id, invited_by, state, display_name_snapshot, username_snapshot, responded_at)
  select result_id, u.id, d.owner_id,
         case when u.id = d.owner_id then 'creator' when u.id = caller then 'accepted' else 'invited' end,
         coalesce(p.display_name, p.username::text, 'ATHLTH'), p.username::text,
         case when u.id = d.owner_id or u.id = caller then pg_catalog.now() end
  from (values (d.owner_id, 0), (d.partner_id, 1)) as u(id, ordinal)
  left join public.social_profile_cards p on p.user_id = u.id
  order by u.ordinal;
  perform pg_catalog.set_config('athlth.shared_start_session', '', true);

  -- The organizer gets an invitation row for the other athlete as usual; when
  -- the invited athlete goes first, tell the organizer the room is open.
  if caller = d.partner_id then
    perform private.notify_workout_room(p_source, caller, 'Shared workout updated',
      coalesce(caller_name, 'Your training partner') || ' started your shared workout. Start yours when you are ready.');
  end if;
  return result_id;
end;
$start$;
revoke all on function public.start_remote_shared_workout(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.start_remote_shared_workout(uuid, jsonb) to authenticated;
