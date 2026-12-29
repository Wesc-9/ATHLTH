-- «Who can add content» in club settings now also covers the club library, and
-- a coach counts as one of those who run the club. Members can add a copy of
-- their own workout. The copy is only for the club, and never changes by itself
-- when the original is edited or deleted.
create or replace function private.can_create_community_group_content(p_group_id uuid, p_user_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, private as $$
  select
    (select auth.uid()) is not null
    and p_user_id = (select auth.uid())
    and exists (
      select 1
      from public.community_groups g
      left join public.community_group_members gm
        on gm.group_id = g.id
       and gm.user_id = p_user_id
      where g.id = p_group_id
        and (
          g.creator_id = p_user_id
          or gm.role in ('owner', 'admin', 'contributor')
          or (gm.role = 'member' and (
            g.members_can_create_content = true
            or exists (
              select 1 from public.community_group_captains c
              where c.group_id = g.id and c.user_id = p_user_id
                and c.starts_at <= now() and (c.ends_at is null or c.ends_at > now()))))
        )
    );
$$;

alter table public.community_group_library_items
  add column if not exists added_by uuid references auth.users(id) on delete set null,
  -- Set only for a copy of someone's own workout. It leaves with its author.
  add column if not exists author_id uuid references auth.users(id) on delete cascade,
  add column if not exists payload text;
alter table public.community_group_library_items
  add constraint community_group_library_items_payload_check check (
    (payload is null and author_id is null)
    or (payload is not null and author_id is not null and kind = 'workout'
        and octet_length(payload) between 2 and 524288));
create index if not exists community_group_library_items_added_by_idx
  on public.community_group_library_items(added_by) where added_by is not null;
create index if not exists community_group_library_items_author_idx
  on public.community_group_library_items(author_id) where author_id is not null;

create or replace function public.community_group_add_library_item(p_club uuid, p_kind text, p_catalog uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, public, private as $$
declare v_title text;
begin
  if auth.uid() is null or p_club is null or p_catalog is null
     or not coalesce(private.can_create_community_group_content(p_club, auth.uid()), false) then
    raise exception 'Not allowed to add content to this club';
  end if;
  -- Lock per group so concurrent inserts cannot bypass the list cap.
  perform pg_advisory_xact_lock(hashtextextended('club-library:' || p_club::text, 0));
  if p_kind = 'plan' then
    select title into v_title from public.training_plan_catalog where id = p_catalog and is_published = true;
  elsif p_kind = 'workout' then
    select title into v_title from public.workout_template_catalog where id = p_catalog and is_published = true;
  elsif p_kind = 'route' then
    select name into v_title from public.public_trails where id = p_catalog;
  else raise exception 'Invalid catalog kind';
  end if;
  if v_title is null then raise exception 'Published catalog item required'; end if;
  if exists (select 1 from public.community_group_library_items
      where group_id = p_club and kind = p_kind and catalog_id = p_catalog) then return; end if;
  if (select count(*) from public.community_group_library_items where group_id = p_club) >= 100 then
    raise exception 'Club library is full';
  end if;
  insert into public.community_group_library_items(group_id, kind, catalog_id, title, added_by)
  values (p_club, p_kind, p_catalog, v_title, auth.uid())
  on conflict (group_id, kind, catalog_id) do nothing;
end $$;
revoke all on function public.community_group_add_library_item(uuid, text, uuid) from public, anon;
grant execute on function public.community_group_add_library_item(uuid, text, uuid) to authenticated;

-- Sharing the same workout again replaces the copy in the club.
create function public.community_group_share_own_workout_v1(
  p_club uuid, p_source uuid, p_title text, p_payload text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_title text := pg_catalog.btrim(coalesce(p_title, ''));
  v_author uuid;
  v_exists boolean;
begin
  if auth.uid() is null or p_club is null or p_source is null
     or not coalesce(private.can_create_community_group_content(p_club, auth.uid()), false) then
    raise exception 'Not allowed to add content to this club';
  end if;
  if pg_catalog.char_length(v_title) not between 1 and 160 or p_payload is null
     or pg_catalog.octet_length(p_payload) > 524288
     or pg_catalog.jsonb_typeof(p_payload::jsonb) is distinct from 'object' then
    raise exception 'Invalid workout';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('club-library:' || p_club::text, 0));
  select i.author_id, true into v_author, v_exists from public.community_group_library_items i
    where i.group_id = p_club and i.kind = 'workout' and i.catalog_id = p_source;
  if coalesce(v_exists, false) then
    if v_author is distinct from auth.uid() then raise exception 'Shared by someone else'; end if;
    update public.community_group_library_items set title = v_title, payload = p_payload
      where group_id = p_club and kind = 'workout' and catalog_id = p_source;
    return;
  end if;
  if (select count(*) from public.community_group_library_items where group_id = p_club) >= 100 then
    raise exception 'Club library is full';
  end if;
  insert into public.community_group_library_items(group_id, kind, catalog_id, title, added_by, author_id, payload)
  values (p_club, 'workout', p_source, v_title, auth.uid(), auth.uid(), p_payload);
end $$;
revoke all on function public.community_group_share_own_workout_v1(uuid, uuid, text, text) from public, anon;
grant execute on function public.community_group_share_own_workout_v1(uuid, uuid, text, text) to authenticated;

-- Administrators can remove anything. Others can take back what they added.
create or replace function public.community_group_remove_library_item(p_item uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, public, private as $$
declare v_group uuid; v_added uuid;
begin
  select group_id, added_by into v_group, v_added
    from public.community_group_library_items where id = p_item for update;
  if auth.uid() is null or v_group is null
     or not (coalesce(private.can_manage_community_group(v_group), false) or coalesce(v_added = auth.uid(), false)) then
    raise exception 'Not allowed to remove this content';
  end if;
  delete from public.community_group_library_items where id = p_item;
end $$;
revoke all on function public.community_group_remove_library_item(uuid) from public, anon;
grant execute on function public.community_group_remove_library_item(uuid) to authenticated;
