
-- Marketplace publications are deliberately separate from private account sync
-- and from direct-message attachments. Only an explicit publication can appear.
create table if not exists public.athlth_library_publications (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  source_id uuid not null,
  kind text not null check (kind in ('plan','workout','recovery')),
  title text not null check (char_length(btrim(title)) between 1 and 160),
  summary text not null default '' check (char_length(summary) <= 1000),
  visibility text not null check (visibility in ('public','friends')),
  payload text not null check (octet_length(payload) between 2 and 1048576),
  created_at timestamptz not null default now(),
  unique(owner_id,source_id)
);
alter table public.athlth_library_publications enable row level security;
revoke all on public.athlth_library_publications from anon, authenticated;
grant select, insert, update, delete on public.athlth_library_publications to authenticated;
create policy athlth_marketplace_read on public.athlth_library_publications
 for select to authenticated using (
 owner_id = (select auth.uid()) or (
  not private.is_blocked(owner_id) and
  (visibility = 'public' or (visibility = 'friends' and private.are_friends(owner_id)))
 ));
create policy athlth_marketplace_insert on public.athlth_library_publications
 for insert to authenticated with check (owner_id = (select auth.uid()));
create policy athlth_marketplace_update on public.athlth_library_publications
 for update to authenticated using (owner_id = (select auth.uid()))
 with check (owner_id = (select auth.uid()));
create policy athlth_marketplace_delete on public.athlth_library_publications
 for delete to authenticated using (owner_id = (select auth.uid()));
create index athlth_marketplace_kind_title_idx
 on public.athlth_library_publications(kind, lower(title), id);
create index athlth_marketplace_owner_idx on public.athlth_library_publications(owner_id);

-- Existing published exercises remain public. Previously direct-shared
-- exercises are not retrospectively published by this migration.
alter table public.exercise_marketplace
 add column if not exists visibility text not null default 'public'
 check (visibility in ('public','friends'));
drop policy if exists exercise_marketplace_list_public on public.exercise_marketplace;
create policy exercise_marketplace_list_public on public.exercise_marketplace
 for select to authenticated using (
 creator_id = (select auth.uid()) or (
  not private.is_blocked(creator_id) and
  (visibility = 'public' or (visibility = 'friends' and private.are_friends(creator_id)))
 ));
grant update on public.exercise_marketplace to authenticated;
create policy exercise_marketplace_creator_update on public.exercise_marketplace
 for update to authenticated using (creator_id = (select auth.uid()))
 with check (creator_id = (select auth.uid()));
create trigger validate_exercise_marketplace_update_trigger
 before update on public.exercise_marketplace for each row
 execute function public.validate_exercise_marketplace_insert();

-- No coordinates, workout payloads or exercise instructions in the browse
-- response. Existing source RLS remains in force (security invoker).
create or replace function public.search_athlth_library_marketplace(
 p_kind text default 'all', p_scope text default 'all',
 p_query text default '', p_offset integer default 0
)
returns table(id uuid, owner_id uuid, kind text, source_type text,
 title text, summary text, creator_username text, visibility text)
language sql stable security invoker set search_path = ''
as $$
 with listings as (
  select x.id,x.owner_id,x.kind,'publication'::text as source_type,
   x.title,x.summary,coalesce(p.username,'') as creator_username,x.visibility
  from public.athlth_library_publications x
  left join public.profiles p on p.id=x.owner_id
  where p_kind in ('all',x.kind)
  union all
  select s.id,s.owner_id,'plan','social_plan',s.title,s.summary,
   coalesce(p.username,''),s.visibility
  from public.social_training_plans s
  left join public.profiles p on p.id=s.owner_id
  where p_kind in ('all','plan') and s.copied_from_plan_id is null
   and not exists (
    select 1 from public.athlth_library_publications x
    where x.owner_id=s.owner_id and x.source_id=s.id and x.kind='plan'
   )
  union all
  select e.id,e.creator_id,'exercise','exercise',e.exercise_name,
   concat_ws(' · ',nullif(array_to_string(e.primary_muscles,', '),''),
                    nullif(array_to_string(e.equipment,', '),'')),
   e.creator_username,e.visibility
  from public.exercise_marketplace e
  where p_kind in ('all','exercise')
  union all
  select r.id,r.owner_id,'route','community_route',r.title,
   round(r.distance_kilometers::numeric,1)::text || ' km',
   coalesce(p.username,''),r.visibility
  from public.community_routes r
  left join public.profiles p on p.id=r.owner_id
  where p_kind in ('all','route')
   and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 )
 select l.id,l.owner_id,l.kind,l.source_type,l.title,l.summary,l.creator_username,l.visibility
 from listings l
 where (select auth.uid()) is not null
 and l.visibility in ('public','friends')
 and (p_scope='all' or p_scope=l.visibility)
 and not private.is_blocked(l.owner_id)
 and (l.owner_id=(select auth.uid()) or l.visibility='public' or private.are_friends(l.owner_id))
 and (coalesce(p_query,'')='' or strpos(
  lower(l.title || ' ' || coalesce(l.summary,'') || ' ' || coalesce(l.creator_username,'')),
  lower(left(p_query,200)))>0)
 order by lower(l.title), l.source_type, l.id
 limit 50 offset greatest(0,least(coalesce(p_offset,0),1000000));
$$;
revoke all on function public.search_athlth_library_marketplace(text,text,text,integer) from public, anon;
grant execute on function public.search_athlth_library_marketplace(text,text,text,integer) to authenticated;
