-- Revisioned common pace negotiation; personal goals and workout revisions stay separate.
create table public.social_workout_lobby_pace_proposals (
  source_workout_id uuid not null references public.social_workout_draft_lobbies(source_workout_id) on delete cascade,
  revision integer not null check (revision > 0),
  expected_revision integer not null check (expected_revision >= 0),
  actor_id uuid not null references auth.users(id),
  proposer_id uuid not null references auth.users(id),
  action text not null check (action in ('propose','accept','decline')),
  seconds_per_km double precision not null check (seconds_per_km between 60 and 3600),
  created_at timestamptz not null default now(),
  primary key (source_workout_id,revision)
);
alter table public.social_workout_lobby_pace_proposals enable row level security;
revoke all on public.social_workout_lobby_pace_proposals from public, anon, authenticated;
grant select, insert on public.social_workout_lobby_pace_proposals to authenticated;
create policy lobby_pace_proposals_read on public.social_workout_lobby_pace_proposals
for select to authenticated using (exists (
  select 1 from public.social_workout_draft_lobbies d
  where d.source_workout_id = social_workout_lobby_pace_proposals.source_workout_id
    and (select auth.uid()) in (d.owner_id,d.partner_id)
    and d.cancelled_at is null
));
create policy lobby_pace_proposals_insert on public.social_workout_lobby_pace_proposals
for insert to authenticated with check (
  actor_id = (select auth.uid()) and exists (
    select 1 from public.social_workout_draft_lobbies d
    join public.social_workout_lobby_pace_options o using (source_workout_id)
    where d.source_workout_id = social_workout_lobby_pace_proposals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id)
      and proposer_id in (d.owner_id,d.partner_id)
      and d.cancelled_at is null and o.mode = 'shared'
  )
);
-- Invoker trigger also validates direct Data API inserts; serializes competing
-- replies and rejects stale versions. Does not grant privileges to any caller.
create function public.validate_social_workout_pace_proposal()
returns trigger language plpgsql security invoker set search_path = '' as $$
declare
  previous public.social_workout_lobby_pace_proposals%rowtype;
  caller uuid := auth.uid();
begin
  if caller is null or new.actor_id is distinct from caller then
    raise exception 'Not authorized' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.social_workout_draft_lobbies d
    join public.social_workout_lobby_pace_options o using (source_workout_id)
    where d.source_workout_id = new.source_workout_id
      and caller in (d.owner_id,d.partner_id) and d.cancelled_at is null and o.mode='shared'
  ) then raise exception 'Shared pace unavailable' using errcode='42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.source_workout_id::text, 48219));
  if exists (
    select 1 from public.social_workout_sessions s
    where s.source_workout_id = new.source_workout_id
      and (s.coordinated_start_at is not null or s.status = 'completed'
        or exists(select 1 from public.social_workout_participants p where p.session_id=s.id and p.workout_started_at is not null))
  ) then raise exception 'Workout already started'; end if;
  select * into previous from public.social_workout_lobby_pace_proposals
    where source_workout_id = new.source_workout_id order by revision desc limit 1;
  if new.expected_revision <> coalesce(previous.revision,0) then
    raise exception 'Pace proposal changed; refresh and try again' using errcode='40001';
  end if;
  new.revision := coalesce(previous.revision,0)+1;
  new.created_at := now();
  if new.action='propose' then
    new.proposer_id := caller;
    if new.seconds_per_km is null or not (new.seconds_per_km between 60 and 3600) then
      raise exception 'Invalid pace';
    end if;
  elsif new.action in ('accept','decline') then
    if previous.revision is null or previous.action <> 'propose' or previous.proposer_id = caller then
      raise exception 'No pending proposal from another participant';
    end if;
    new.proposer_id := previous.proposer_id;
    new.seconds_per_km := previous.seconds_per_km;
  else raise exception 'Invalid action';
  end if;
  -- The proposal is public to the two members only. No private goal is read
  -- into it. An explicit accept/propose sets only the caller's personal goal.
  if new.action in ('propose','accept') then
    insert into public.social_workout_lobby_pace_goals
      (source_workout_id,user_id,choice,seconds_per_km,visibility)
    values(new.source_workout_id,caller,'shared',new.seconds_per_km,'visible')
    on conflict (source_workout_id,user_id) do update
      set choice='shared', seconds_per_km=excluded.seconds_per_km;
  elsif new.action='decline' then
    -- Declining a shared pace is not declining the invitation.
    update public.social_workout_lobby_pace_goals
      set choice='none', seconds_per_km=null, ghost_enabled=false
      where source_workout_id=new.source_workout_id and user_id=caller and choice='shared';
  end if;
  return new;
end;
$$;
revoke all on function public.validate_social_workout_pace_proposal() from public, anon, authenticated;
create trigger validate_lobby_pace_proposal before insert on public.social_workout_lobby_pace_proposals
for each row execute function public.validate_social_workout_pace_proposal();
