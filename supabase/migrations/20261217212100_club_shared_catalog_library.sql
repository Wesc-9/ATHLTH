-- Club library: only published ATHLTH catalog references, not copies of
-- members' personal schedules, workouts, or routes.
create table public.community_group_library_items (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  kind text not null check (kind in ('plan','workout','route')),
  catalog_id uuid not null,
  title text not null,
  created_at timestamptz not null default now(),
  unique(group_id,kind,catalog_id)
);
create index community_group_library_items_group_idx on public.community_group_library_items(group_id,created_at desc);
alter table public.community_group_library_items enable row level security;
revoke all on public.community_group_library_items from public,anon,authenticated;
grant select on public.community_group_library_items to authenticated;
create policy community_group_library_member_read on public.community_group_library_items
  for select to authenticated using (
    private.can_manage_community_group(group_id)
    or exists (select 1 from public.community_group_members m
      where m.group_id=community_group_library_items.group_id and m.user_id=(select auth.uid()))
  );

create function public.community_group_add_library_item(p_club uuid,p_kind text,p_catalog uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public,private as $$
declare v_title text;
begin
  if auth.uid() is null or p_club is null or p_catalog is null
     or not coalesce(private.can_manage_community_group(p_club),false) then
    raise exception 'Club administrator required';
  end if;
  -- Lock per group so concurrent inserts cannot bypass the list cap.
  perform pg_advisory_xact_lock(hashtextextended('club-library:'||p_club::text,0));
  if p_kind='plan' then
    select title into v_title from public.training_plan_catalog where id=p_catalog and is_published=true;
  elsif p_kind='workout' then
    select title into v_title from public.workout_template_catalog where id=p_catalog and is_published=true;
  elsif p_kind='route' then
    select name into v_title from public.public_trails where id=p_catalog;
  else raise exception 'Invalid catalog kind';
  end if;
  if v_title is null then raise exception 'Published catalog item required'; end if;
  if exists(select 1 from public.community_group_library_items
      where group_id=p_club and kind=p_kind and catalog_id=p_catalog) then return; end if;
  if (select count(*) from public.community_group_library_items where group_id=p_club)>=100 then
    raise exception 'Club library is full';
  end if;
  insert into public.community_group_library_items(group_id,kind,catalog_id,title)
  values(p_club,p_kind,p_catalog,v_title)
  on conflict(group_id,kind,catalog_id) do nothing;
end $$;

create function public.community_group_remove_library_item(p_item uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public,private as $$
declare v_group uuid;
begin
  select group_id into v_group from public.community_group_library_items where id=p_item for update;
  if auth.uid() is null or v_group is null or not coalesce(private.can_manage_community_group(v_group),false) then
    raise exception 'Club administrator required';
  end if;
  delete from public.community_group_library_items where id=p_item;
end $$;
revoke all on function public.community_group_add_library_item(uuid,text,uuid),
  public.community_group_remove_library_item(uuid) from public,anon,authenticated;
grant execute on function public.community_group_add_library_item(uuid,text,uuid),
  public.community_group_remove_library_item(uuid) to authenticated;
