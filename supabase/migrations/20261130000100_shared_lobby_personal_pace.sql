-- A personal pace is independent of the shared workout recipe and approval.
-- Membership is checked against the existing draft, not client metadata.
create table public.social_workout_lobby_pace_goals (
  source_workout_id uuid not null references public.social_workout_draft_lobbies(source_workout_id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  choice text not null check (choice in ('shared','personal','hidden','none')),
  seconds_per_km double precision,
  primary key (source_workout_id,user_id),
  constraint lobby_pace_valid check (
    (choice = 'none' and seconds_per_km is null) or
    (choice in ('shared','personal','hidden') and seconds_per_km is not null and seconds_per_km between 60 and 3600)
  )
);
alter table public.social_workout_lobby_pace_goals enable row level security;
revoke all on public.social_workout_lobby_pace_goals from public, anon, authenticated;
grant select, insert, update on public.social_workout_lobby_pace_goals to authenticated;

create policy lobby_pace_own_insert on public.social_workout_lobby_pace_goals
for insert to authenticated with check (
  user_id = (select auth.uid()) and exists (
    select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_lobby_pace_goals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id) and d.cancelled_at is null)
);
create policy lobby_pace_own_update on public.social_workout_lobby_pace_goals
for update to authenticated using (
  user_id = (select auth.uid()) and exists (
    select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_lobby_pace_goals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id) and d.cancelled_at is null)
) with check (
  user_id = (select auth.uid()) and exists (
    select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_lobby_pace_goals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id) and d.cancelled_at is null)
);

-- The invitation mode is visible to both athletes; private pace values are not.
create table public.social_workout_lobby_pace_options (
  source_workout_id uuid primary key references public.social_workout_draft_lobbies(source_workout_id) on delete cascade,
  mode text not null check (mode in ('shared','hidden','none'))
);
alter table public.social_workout_lobby_pace_options enable row level security;
revoke all on public.social_workout_lobby_pace_options from public, anon, authenticated;
grant select, insert, update on public.social_workout_lobby_pace_options to authenticated;
create policy lobby_pace_option_members_read on public.social_workout_lobby_pace_options
for select to authenticated using (exists (
  select 1 from public.social_workout_draft_lobbies d
  where d.source_workout_id = social_workout_lobby_pace_options.source_workout_id
    and (select auth.uid()) in (d.owner_id,d.partner_id) and d.cancelled_at is null
));
create policy lobby_pace_option_owner_insert on public.social_workout_lobby_pace_options
for insert to authenticated with check (exists (
  select 1 from public.social_workout_draft_lobbies d
  where d.source_workout_id = social_workout_lobby_pace_options.source_workout_id
    and d.owner_id = (select auth.uid()) and d.cancelled_at is null
));
create policy lobby_pace_option_owner_update on public.social_workout_lobby_pace_options
for update to authenticated using (exists (
  select 1 from public.social_workout_draft_lobbies d
  where d.source_workout_id = social_workout_lobby_pace_options.source_workout_id
    and d.owner_id = (select auth.uid()) and d.cancelled_at is null
)) with check (exists (
  select 1 from public.social_workout_draft_lobbies d
  where d.source_workout_id = social_workout_lobby_pace_options.source_workout_id
    and d.owner_id = (select auth.uid()) and d.cancelled_at is null
));

create policy lobby_pace_members_read on public.social_workout_lobby_pace_goals
for select to authenticated using (
  exists (select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_lobby_pace_goals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id)
      and social_workout_lobby_pace_goals.user_id in (d.owner_id,d.partner_id)
      and (social_workout_lobby_pace_goals.user_id = (select auth.uid()) or (social_workout_lobby_pace_goals.choice <> 'hidden' and not exists (select 1 from public.social_workout_lobby_pace_options o where o.source_workout_id = d.source_workout_id and o.mode in ('hidden','none'))))
      and d.cancelled_at is null)
);
