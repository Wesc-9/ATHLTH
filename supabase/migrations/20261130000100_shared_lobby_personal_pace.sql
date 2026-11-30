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

create policy lobby_pace_members_read on public.social_workout_lobby_pace_goals
for select to authenticated using (
  exists (select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_lobby_pace_goals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id)
      and social_workout_lobby_pace_goals.user_id in (d.owner_id,d.partner_id)
      and (social_workout_lobby_pace_goals.user_id = (select auth.uid()) or social_workout_lobby_pace_goals.choice = 'shared' or social_workout_lobby_pace_goals.choice = 'personal' or social_workout_lobby_pace_goals.choice = 'none')
      and d.cancelled_at is null)
);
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
