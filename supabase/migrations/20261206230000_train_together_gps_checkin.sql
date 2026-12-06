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
     or (v_draft.partner_approved_revision is distinct from v_draft.revision
         and coalesce(new.invite_payload->>'startIndependently','false') <> 'true') then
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


-- Explicit independent start may open a draft with the owner's approval only.
create or replace function public.open_approved_shared_workout_lobby(
 p_source uuid, p_payload jsonb, p_creator_name text, p_creator_username text,
 p_partner_id uuid, p_partner_name text, p_partner_username text
) returns uuid language plpgsql security invoker set search_path='' as $$
declare
 d public.social_workout_draft_lobbies%rowtype;
 snapshot jsonb;
 result_id uuid;
 caller uuid := auth.uid();
begin
 if caller is null then raise exception 'Sign in required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_source::text, 73951));
 select * into d from public.social_workout_draft_lobbies where source_workout_id=p_source;
 if not found or d.owner_id is distinct from caller or d.partner_id is distinct from p_partner_id
   or d.cancelled_at is not null or d.proposed_start is not null
   or d.owner_approved_revision is distinct from d.revision
   or (d.partner_approved_revision is distinct from d.revision
       and coalesce(p_payload->>'startIndependently','false') <> 'true')
   or public.social_workout_pace_gate(p_source) <> 'ready'
 then raise exception 'Approved shared workout unavailable' using errcode='42501'; end if;
 snapshot := d.workout_snapshot::jsonb;
 if (snapshot->>'id')::uuid is distinct from p_source
   or (p_payload #>> '{workout,id}')::uuid is distinct from p_source
   or p_payload->>'participationMode' is distinct from d.participation_mode
   or snapshot->>'title' is null or snapshot->>'kind' is null
 then raise exception 'Invalid shared workout payload'; end if;
 -- A member may have opened this lobby on another device in the meantime.
 select s.id into result_id from public.social_workout_sessions s
 where s.creator_id=caller and s.status='active'
   and (s.invite_payload #>> '{workout,id}')::uuid=p_source
 order by s.created_at desc limit 1;
 if result_id is not null then return result_id; end if;
 result_id := gen_random_uuid();
 insert into public.social_workout_sessions(id,creator_id,title,workout_kind,status,started_at,invite_payload)
 values(result_id,caller,snapshot->>'title',snapshot->>'kind','active',now(),
   p_payload || jsonb_build_object('workout',snapshot,'participationMode',d.participation_mode,
                                 'maxParticipants',2,'startIndependently',coalesce(p_payload->>'startIndependently','false') = 'true'));
 insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot,username_snapshot,responded_at)
 values(result_id,caller,caller,'creator',p_creator_name,p_creator_username,now()),
       (result_id,d.partner_id,caller,'invited',p_partner_name,p_partner_username,null);
 return result_id;
end;
$$;
revoke all on function public.open_approved_shared_workout_lobby(uuid,jsonb,text,text,uuid,text,text) from public,anon,authenticated;
grant execute on function public.open_approved_shared_workout_lobby(uuid,jsonb,text,text,uuid,text,text) to authenticated;

-- An independent host start is NOT permission for an unapproved guest to record.
-- Preserve all existing participant identity, readiness and start triggers.
create function private.guard_shared_guest_recipe_ready()
returns trigger language plpgsql security definer set search_path='' as $guest$
declare d public.social_workout_draft_lobbies%rowtype; s public.social_workout_sessions%rowtype;
begin
  if not ((new.ready_at is not null and new.ready_at is distinct from old.ready_at)
       or (new.workout_started_at is not null and new.workout_started_at is distinct from old.workout_started_at)) then
    return new;
  end if;
  select * into s from public.social_workout_sessions where id=new.session_id;
  if not found or new.user_id=s.creator_id or coalesce(s.invite_payload->>'startIndependently','false') <> 'true'
     or not pg_input_is_valid(coalesce(s.invite_payload #>> '{workout,id}',''), 'uuid') then return new; end if;
  select * into d from public.social_workout_draft_lobbies
    where source_workout_id=(s.invite_payload #>> '{workout,id}')::uuid for share;
  if not found then return new; end if;
  if auth.uid() is distinct from new.user_id or d.partner_id is distinct from new.user_id
     or d.cancelled_at is not null or d.proposed_start is not null
     or d.owner_approved_revision is distinct from d.revision
     or d.partner_approved_revision is distinct from d.revision
     or new.state <> 'accepted'
     or (s.invite_payload->'workout') - 'gearIDs' - 'spotifyPlaylist' - 'spotifyAutoplayOnStart'
          is distinct from (d.workout_snapshot::jsonb) - 'gearIDs' - 'spotifyPlaylist' - 'spotifyAutoplayOnStart'
     or (select case when pg_input_is_valid(m.attachment_payload,'jsonb')
            then m.attachment_payload::jsonb ->> 'decision' end
         from public.direct_messages m
         where m.attachment_kind='workout' and m.share_version=3
           and m.source_object_id=d.source_workout_id and m.source_owner_id=d.owner_id
           and m.sender_id=d.partner_id and m.recipient_id=d.owner_id and m.deleted_at is null
         order by m.created_at desc,m.id desc limit 1) is distinct from 'accepted'
  then raise exception 'Accept and approve the current shared workout before recording' using errcode='42501'; end if;
  return new;
end;
$guest$;
revoke all on function private.guard_shared_guest_recipe_ready() from public, anon, authenticated;
create trigger guard_shared_guest_recipe_ready
before update of ready_at, workout_started_at on public.social_workout_participants
for each row execute function private.guard_shared_guest_recipe_ready();


-- Participant-scoped completed totals, not live samples or HealthKit identifiers.
-- Do not expose route, heart rate, calories or unrelated workout history.
create table public.social_workout_final_results (
  session_id uuid not null references public.social_workout_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  recorded_start timestamptz not null,
  recorded_end timestamptz not null,
  duration_seconds double precision not null check (duration_seconds between 0 and 86400),
  distance_meters double precision check (distance_meters between 0 and 1000000),
  exercise_count integer check (exercise_count between 0 and 1000),
  created_at timestamptz not null default now(),
  primary key(session_id,user_id),
  check(recorded_end >= recorded_start)
);
alter table public.social_workout_final_results enable row level security;
revoke all on public.social_workout_final_results from public,anon,authenticated;
grant select on public.social_workout_final_results to authenticated;
grant insert(session_id,user_id,recorded_start,recorded_end,duration_seconds,distance_meters,exercise_count)
  on public.social_workout_final_results to authenticated;
create policy final_results_members_read on public.social_workout_final_results
for select to authenticated using (
  exists(select 1 from public.social_workout_participants p
    where p.session_id=social_workout_final_results.session_id and p.user_id=(select auth.uid())
      and p.state in ('creator','accepted'))
  and ((select auth.uid())=user_id or not private.is_blocked(user_id))
);
create policy final_results_self_write on public.social_workout_final_results
for insert to authenticated with check (
  user_id=(select auth.uid())
  and exists(select 1 from public.social_workout_participants p
    join public.social_workout_sessions s on s.id=p.session_id
    where p.session_id=social_workout_final_results.session_id and p.user_id=(select auth.uid())
      and p.state in ('creator','accepted') and p.workout_started_at is not null
      and p.workout_finished_at is null and p.launch_failed_at is null
      and s.status='active' and s.coordinated_start_at is not null
      and recorded_start >= s.coordinated_start_at - interval '2 minutes'
      and recorded_end <= clock_timestamp() + interval '5 minutes')
);
create function public.finish_social_workout_with_result(
  p_session_id uuid, p_started_at timestamptz, p_ended_at timestamptz,
  p_duration_seconds double precision, p_distance_meters double precision,
  p_exercise_count integer
) returns void language plpgsql security invoker set search_path='' as $finish$
declare actor uuid:=auth.uid(); athlete public.social_workout_participants%rowtype;
begin
  if actor is null then raise exception 'Sign in required' using errcode='42501'; end if;
  select * into athlete from public.social_workout_participants
    where session_id=p_session_id and user_id=actor for update;
  if not found or athlete.state not in ('creator','accepted') or athlete.workout_started_at is null
     or athlete.launch_failed_at is not null then
    raise exception 'No started shared workout' using errcode='42501';
  end if;
  if athlete.workout_finished_at is not null then return; end if;
  insert into public.social_workout_final_results(
    session_id,user_id,recorded_start,recorded_end,duration_seconds,distance_meters,exercise_count)
    values(p_session_id,actor,p_started_at,p_ended_at,p_duration_seconds,p_distance_meters,p_exercise_count)
    on conflict(session_id,user_id) do nothing;
  update public.social_workout_participants set workout_finished_at=clock_timestamp()
    where id=athlete.id and user_id=actor and workout_finished_at is null;
  if not found then raise exception 'Workout finish unavailable'; end if;
end;
$finish$;
revoke all on function public.finish_social_workout_with_result(uuid,timestamptz,timestamptz,double precision,double precision,integer)
from public,anon,authenticated;
grant execute on function public.finish_social_workout_with_result(uuid,timestamptz,timestamptz,double precision,double precision,integer)
to authenticated;
