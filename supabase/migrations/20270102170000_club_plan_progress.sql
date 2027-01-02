-- One row per member and club-plan workout: done, skipped, or moved.
-- The club plan itself stays on the club. This does not write the member's library.

create table if not exists public.community_group_plan_progress (
  group_id uuid not null references public.community_groups(id) on delete cascade,
  item_id uuid not null,
  session_id uuid not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null check (status in ('done', 'skipped', 'moved')),
  moved_to date,
  updated_at timestamptz not null default now(),
  primary key (group_id, session_id, user_id)
);
create index if not exists community_group_plan_progress_item_idx
  on public.community_group_plan_progress(group_id, item_id, session_id);
alter table public.community_group_plan_progress enable row level security;
revoke all on public.community_group_plan_progress from anon, authenticated;
grant select on public.community_group_plan_progress to authenticated;
drop policy if exists club_plan_progress_read on public.community_group_plan_progress;
create policy club_plan_progress_read on public.community_group_plan_progress
  for select to authenticated
  using (private.is_community_group_member(group_id, (select auth.uid())));

create or replace function public.set_club_plan_progress(
  p_club uuid, p_item uuid, p_session uuid, p_status text, p_moved_to date default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not private.is_community_group_member(p_club, auth.uid()) then
    raise exception 'Session unavailable';
  end if;
  if p_status not in ('done', 'skipped', 'moved') then raise exception 'Invalid choice'; end if;
  if not exists (
    select 1 from public.community_group_training_plans t
    where t.group_id = p_club and t.item_id = p_item
  ) then raise exception 'The plan is not active for the club'; end if;
  insert into public.community_group_plan_progress(
    group_id, item_id, session_id, user_id, status, moved_to)
  values (p_club, p_item, p_session, auth.uid(), p_status, p_moved_to)
  on conflict (group_id, session_id, user_id) do update
    set status = excluded.status, moved_to = excluded.moved_to, item_id = excluded.item_id,
        updated_at = now();
end $$;
revoke all on function public.set_club_plan_progress(uuid, uuid, uuid, text, date) from public, anon;
grant execute on function public.set_club_plan_progress(uuid, uuid, uuid, text, date) to authenticated;
