-- The club library takes copies of plans, workouts, exercises and routes that a
-- member made. Exercises are stored under the kind «workout», with the real kind
-- beside it, because older app versions only know plan, workout and route.
alter table public.community_group_library_items add column if not exists content_kind text;
update public.community_group_library_items set content_kind = kind
  where payload is not null and content_kind is null;
alter table public.community_group_library_items
  drop constraint if exists community_group_library_items_payload_check;
alter table public.community_group_library_items
  add constraint community_group_library_items_payload_check check (
    (payload is null and author_id is null and content_kind is null)
    or (payload is not null and author_id is not null and content_kind is not null
        and content_kind in ('plan', 'workout', 'exercise', 'route')
        and kind = case content_kind when 'exercise' then 'workout' else content_kind end
        and octet_length(payload) between 2 and 1048576));

-- Replaces the version for workouts only, which no released app has used.
drop function if exists public.community_group_share_own_workout_v1(uuid, uuid, text, text);

-- Sharing the same item again replaces the copy in the club.
create function public.community_group_share_own_content_v1(
  p_club uuid, p_kind text, p_source uuid, p_title text, p_payload text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_title text := pg_catalog.btrim(coalesce(p_title, ''));
  v_kind text := case p_kind when 'exercise' then 'workout' else p_kind end;
  v_author uuid;
  v_exists boolean;
begin
  if auth.uid() is null or p_club is null or p_source is null
     or not coalesce(private.can_create_community_group_content(p_club, auth.uid()), false) then
    raise exception 'Not allowed to add content to this club';
  end if;
  if p_kind is null or p_kind not in ('plan', 'workout', 'exercise', 'route')
     or pg_catalog.char_length(v_title) not between 1 and 160 or p_payload is null
     or pg_catalog.octet_length(p_payload) > 1048576
     or pg_catalog.jsonb_typeof(p_payload::jsonb) is distinct from 'object' then
    raise exception 'Invalid content';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('club-library:' || p_club::text, 0));
  select i.author_id, true into v_author, v_exists from public.community_group_library_items i
    where i.group_id = p_club and i.kind = v_kind and i.catalog_id = p_source;
  if coalesce(v_exists, false) then
    if v_author is distinct from auth.uid() then raise exception 'Shared by someone else'; end if;
    update public.community_group_library_items
      set title = v_title, payload = p_payload, content_kind = p_kind
      where group_id = p_club and kind = v_kind and catalog_id = p_source;
    return;
  end if;
  if (select count(*) from public.community_group_library_items where group_id = p_club) >= 100 then
    raise exception 'Club library is full';
  end if;
  insert into public.community_group_library_items(group_id, kind, content_kind, catalog_id, title, added_by, author_id, payload)
  values (p_club, v_kind, p_kind, p_source, v_title, auth.uid(), auth.uid(), p_payload);
end $$;
revoke all on function public.community_group_share_own_content_v1(uuid, text, uuid, text, text) from public, anon;
grant execute on function public.community_group_share_own_content_v1(uuid, text, uuid, text, text) to authenticated;
