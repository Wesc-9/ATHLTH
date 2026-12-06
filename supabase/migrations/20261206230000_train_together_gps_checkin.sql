-- Voluntary GPS-confirmed check-in in a private physical Train Together room.
-- Only the status and server timestamp are stored, never the device coordinates.
-- Keep a separate meeting generation. Editing exercise details must not
-- erase arrival; moving or rescheduling the meeting must invalidate arrival.
alter table public.social_workout_draft_lobbies
  add column checkin_revision integer not null default 1 check (checkin_revision > 0);

create function private.advance_train_together_checkin_revision()
returns trigger language plpgsql security invoker set search_path = pg_catalog as $$
begin
  new.checkin_revision := old.checkin_revision;
  if new.workout_snapshot::jsonb #> '{meetingPoint,latitude}' is distinct from old.workout_snapshot::jsonb #> '{meetingPoint,latitude}'
     or new.workout_snapshot::jsonb #> '{meetingPoint,longitude}' is distinct from old.workout_snapshot::jsonb #> '{meetingPoint,longitude}'
     or new.workout_snapshot::jsonb -> 'scheduledStart' is distinct from old.workout_snapshot::jsonb -> 'scheduledStart'
  then
    new.checkin_revision := old.checkin_revision + 1;
  end if;
  return new;
end;
$$;
revoke all on function private.advance_train_together_checkin_revision() from public, anon, authenticated;
create trigger advance_train_together_checkin_revision
before update on public.social_workout_draft_lobbies
for each row execute function private.advance_train_together_checkin_revision();

create table public.social_workout_room_checkins (
  source_workout_id uuid not null references public.social_workout_draft_lobbies(source_workout_id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  revision integer not null check (revision > 0),
  checked_in_at timestamptz not null default now(),
  primary key (source_workout_id, user_id, revision)
);
alter table public.social_workout_room_checkins enable row level security;
revoke all on public.social_workout_room_checkins from public, anon, authenticated;
grant select on public.social_workout_room_checkins to authenticated;
grant insert (source_workout_id, user_id, revision) on public.social_workout_room_checkins to authenticated;

-- No guest may write or see check-ins before explicitly accepting the
-- invitation. Use the same immutable version-3 response as the app.
create policy room_checkins_members_read on public.social_workout_room_checkins
for select to authenticated using (
  exists (select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_room_checkins.source_workout_id
      and d.checkin_revision = social_workout_room_checkins.revision
      and d.cancelled_at is null and d.participation_mode = 'physical'
      and not private.is_blocked(case when (select auth.uid()) = d.owner_id then d.partner_id else d.owner_id end)
      and ((select auth.uid()) = d.owner_id or (
        (select auth.uid()) = d.partner_id and (
          select case when pg_input_is_valid(m.attachment_payload, 'jsonb')
            then m.attachment_payload::jsonb ->> 'decision' end
          from public.direct_messages m
          where m.attachment_kind = 'workout' and m.share_version = 3
            and m.source_object_id = d.source_workout_id and m.source_owner_id = d.owner_id
            and m.sender_id = d.partner_id and m.recipient_id = d.owner_id and m.deleted_at is null
          order by m.created_at desc, m.id desc limit 1
        ) = 'accepted'
      ))
  )
);
create policy room_checkins_self_insert on public.social_workout_room_checkins
for insert to authenticated with check (
  user_id = (select auth.uid()) and
  exists (select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_room_checkins.source_workout_id
      and d.checkin_revision = social_workout_room_checkins.revision
      and d.cancelled_at is null and d.participation_mode = 'physical'
      and jsonb_typeof(d.workout_snapshot::jsonb -> 'meetingPoint' -> 'latitude') = 'number'
      and jsonb_typeof(d.workout_snapshot::jsonb -> 'meetingPoint' -> 'longitude') = 'number'
      and not private.is_blocked(case when (select auth.uid()) = d.owner_id then d.partner_id else d.owner_id end)
      and ((select auth.uid()) = d.owner_id or (
        (select auth.uid()) = d.partner_id and (
          select case when pg_input_is_valid(m.attachment_payload, 'jsonb')
            then m.attachment_payload::jsonb ->> 'decision' end
          from public.direct_messages m
          where m.attachment_kind = 'workout' and m.share_version = 3
            and m.source_object_id = d.source_workout_id and m.source_owner_id = d.owner_id
            and m.sender_id = d.partner_id and m.recipient_id = d.owner_id and m.deleted_at is null
          order by m.created_at desc, m.id desc limit 1
        ) = 'accepted'
      ))
      -- An accepted late guest may check in while the organizer is training.
      -- No new arrival may be recorded after the caller's recording starts,
      -- or after the workout is cancelled/completed.
      and not exists (select 1 from public.social_workout_sessions s
        where s.creator_id = d.owner_id and lower(s.invite_payload #>> '{workout,id}') = d.source_workout_id::text
          and (s.status in ('completed','cancelled') or exists (
            select 1 from public.social_workout_participants p
            where p.session_id = s.id and p.user_id = (select auth.uid())
              and (p.workout_started_at is not null or p.workout_finished_at is not null or p.state = 'declined')
          )))
  )
);
comment on table public.social_workout_room_checkins is 'Opt-in device-verified presence; not continuous tracking or tamper-proof GPS attestation.';


-- Existing RLS restricts reads to the room's members.
-- Realtime is a refresh hint, not authoritative state.
do $$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime')
     and not exists(select 1 from pg_publication_tables
                    where pubname='supabase_realtime' and schemaname='public'
                      and tablename='social_workout_room_messages') then
    alter publication supabase_realtime add table public.social_workout_room_messages;
  end if;
end $$;

-- Preserve all recipe, approval and cancellation checks for both start modes.
create or replace function private.guard_train_together_live_draft_start()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  v_source uuid;
  v_draft public.social_workout_draft_lobbies%rowtype;
  v_payload jsonb;
  v_snapshot jsonb;
begin
  if old.coordinated_start_at is not null
     or new.coordinated_start_at is null then
    return new;
  end if;

  if new.invite_payload is null
     or new.invite_payload #>> '{workout,id}' is null then
    return new;
  end if;

  v_source := (new.invite_payload #>> '{workout,id}')::uuid;
  select * into v_draft
    from public.social_workout_draft_lobbies
    where source_workout_id = v_source
    for share;
  -- Previous app versions have no shared draft and retain their legacy start.
  if not found then return new; end if;

  if v_draft.owner_id <> new.creator_id
     or v_draft.cancelled_at is not null
     or v_draft.proposed_start is not null
     or v_draft.owner_approved_revision is distinct from v_draft.revision
     or v_draft.partner_approved_revision is distinct from v_draft.revision then
    raise exception 'Both partners must approve the current workout before start';
  end if;

  -- Independent start leaves a pending execution-room invite intact.
  -- Both approvals above still authorize the exact immutable recipe.
  if not exists (
    select 1 from public.social_workout_participants p
    where p.session_id = new.id
      and p.user_id = v_draft.partner_id
      and (p.state = 'accepted' or (
        coalesce(new.invite_payload ->> 'startIndependently', 'false') = 'true'
        and p.state = 'invited'
      ))
  ) then
    raise exception 'The approved training partner has not joined';
  end if;

  if (new.invite_payload ->> 'participationMode') is distinct from
       v_draft.participation_mode then
    raise exception 'Training location differs from the approved draft';
  end if;

  v_payload := (new.invite_payload->'workout')
      - 'gearIDs' - 'spotifyPlaylist' - 'spotifyAutoplayOnStart';
  v_snapshot := (v_draft.workout_snapshot::jsonb)
      - 'gearIDs' - 'spotifyPlaylist' - 'spotifyAutoplayOnStart';
  if v_payload is distinct from v_snapshot then
    raise exception 'Start requires the latest approved workout revision';
  end if;

  return new;
end;
$$;

revoke all on function private.guard_train_together_live_draft_start()
 from public, anon, authenticated;

