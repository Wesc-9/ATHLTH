-- Members who join a club plan are the only ones on its completion list.
-- A club match can name the route and the workout format it is played on.

alter table public.community_group_plan_progress
  drop constraint if exists community_group_plan_progress_status_check;
alter table public.community_group_plan_progress
  add constraint community_group_plan_progress_status_check
  check (status in ('done', 'skipped', 'moved', 'following'));

create or replace function public.set_club_plan_progress(
  p_club uuid, p_item uuid, p_session uuid, p_status text, p_moved_to date default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not private.is_community_group_member(p_club, auth.uid()) then
    raise exception 'Session unavailable';
  end if;
  if p_status not in ('done', 'skipped', 'moved', 'following') then raise exception 'Invalid choice'; end if;
  if p_status <> 'moved' then p_moved_to := null; end if;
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

alter table public.arena_club_match_proposals
  add column if not exists course_id uuid,
  add column if not exists course_name text,
  add column if not exists format_kind text;

grant select (course_id, course_name, format_kind)
  on public.arena_club_match_proposals to authenticated;

create or replace function public.arena_set_club_match_detail(
  p_match uuid, p_course uuid, p_course_name text, p_format_kind text)
returns void language plpgsql security definer set search_path = '' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select * into v from public.arena_club_match_proposals where id = p_match for update;
  if not found or v.status <> 'pending'
     or not coalesce(private.can_manage_community_group(v.challenger_club_id), false)
  then raise exception 'Club administrator required'; end if;
  if p_format_kind is not null and p_format_kind not in
     ('intervals', 'superset', 'circuit', 'emom', 'amrap', 'dropset')
  then raise exception 'Invalid format'; end if;
  if p_course_name is not null and char_length(btrim(p_course_name)) > 120
  then raise exception 'Invalid route'; end if;
  update public.arena_club_match_proposals
     set course_id = p_course,
         course_name = nullif(btrim(coalesce(p_course_name, '')), ''),
         format_kind = p_format_kind
   where id = p_match;
end $$;

revoke all on function public.arena_set_club_match_detail(uuid, uuid, text, text) from public, anon;
grant execute on function public.arena_set_club_match_detail(uuid, uuid, text, text) to authenticated;
