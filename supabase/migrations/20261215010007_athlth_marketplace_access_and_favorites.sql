
create or replace function private.athlth_marketplace_hidden(p_source text,p_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select (select auth.uid()) is not null and exists(select 1 from public.athlth_marketplace_moderation m where m.source_type=p_source and m.item_id=p_id and m.hidden) $$;
create or replace function private.athlth_marketplace_can_interact(p_source text,p_id uuid)
returns boolean language sql stable security invoker set search_path=''
as $$
 select (select auth.uid()) is not null and not private.athlth_marketplace_hidden(p_source,p_id) and exists (
  select 1 from (
   select x.owner_id,x.visibility from public.athlth_library_publications x where p_source='publication' and x.id=p_id
   union all select s.owner_id,s.visibility from public.social_training_plans s where p_source='social_plan' and s.id=p_id and s.copied_from_plan_id is null
   union all select e.creator_id,e.visibility from public.exercise_marketplace e where p_source='exercise' and e.id=p_id
   union all select r.owner_id,r.visibility from public.community_routes r where p_source='community_route' and r.id=p_id
     and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
  ) a where a.owner_id <> (select auth.uid()) and not private.is_blocked(a.owner_id)
   and (a.visibility='public' or (a.visibility='friends' and private.are_friends(a.owner_id)))
 );
$$;
create or replace function private.can_view_training_plan(plan_uuid uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select (select auth.uid()) is not null and exists(
  select 1 from public.social_training_plans p where p.id=plan_uuid and (
   p.owner_id=(select auth.uid()) or (
    not private.is_blocked(p.owner_id) and not private.athlth_marketplace_hidden('social_plan',p.id)
    and (p.visibility='public' or (p.visibility='friends' and private.are_friends(p.owner_id)))
   )
  )
 );
$$;
-- Stable per-source favorites, never shared with other users or exposed in
-- aggregate statistics. The owner can remove a favorite after revocation.
create table public.athlth_marketplace_favorites(
 user_id uuid not null references auth.users(id) on delete cascade,
 source_type text not null check(source_type in ('publication','social_plan','exercise','community_route')),
 item_id uuid not null,
 primary key(user_id,source_type,item_id)
);
alter table public.athlth_marketplace_favorites enable row level security;
revoke all on public.athlth_marketplace_favorites from public,anon,authenticated;
grant select,insert,delete on public.athlth_marketplace_favorites to authenticated;
create policy marketplace_favorites_read on public.athlth_marketplace_favorites for select to authenticated using(user_id=(select auth.uid()));
create policy marketplace_favorites_insert on public.athlth_marketplace_favorites for insert to authenticated with check(user_id=(select auth.uid()) and private.athlth_marketplace_can_interact(source_type,item_id));
create policy marketplace_favorites_delete on public.athlth_marketplace_favorites for delete to authenticated using(user_id=(select auth.uid()));
