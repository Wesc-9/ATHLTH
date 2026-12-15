
-- Marketplace activity filters preserve explicit exercise classification.
alter table public.exercise_marketplace add column if not exists activity_category text;
alter table public.athlth_library_publications add column if not exists activity_category text;
-- Interactions are private per account; only authorized aggregate counts are exposed.
create table public.athlth_marketplace_interactions (
 source_type text not null check (source_type in ('publication','social_plan','exercise','community_route')),
 item_id uuid not null,
 user_id uuid not null references auth.users(id) on delete cascade,
 rating smallint check (rating between 1 and 5),
 downloaded boolean not null default false,
 primary key(source_type,item_id,user_id)
);
alter table public.athlth_marketplace_interactions enable row level security;
revoke all on public.athlth_marketplace_interactions from public,anon,authenticated;
grant select,insert,update on public.athlth_marketplace_interactions to authenticated;

-- The caller's existing source RLS remains in force. The explicit block and
-- visibility checks also cover the older community-route read policy.
create function private.athlth_marketplace_can_interact(p_source text,p_id uuid)
returns boolean language sql stable security invoker set search_path = ''
as $$
 select (select auth.uid()) is not null and exists (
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
revoke all on function private.athlth_marketplace_can_interact(text,uuid) from public,anon;
grant execute on function private.athlth_marketplace_can_interact(text,uuid) to authenticated;

create policy marketplace_interactions_read_own on public.athlth_marketplace_interactions
 for select to authenticated using(user_id=(select auth.uid()));
create policy marketplace_interactions_insert_own on public.athlth_marketplace_interactions
 for insert to authenticated with check(user_id=(select auth.uid()) and private.athlth_marketplace_can_interact(source_type,item_id));
create policy marketplace_interactions_update_own on public.athlth_marketplace_interactions
 for update to authenticated using(user_id=(select auth.uid()))
 with check(user_id=(select auth.uid()) and private.athlth_marketplace_can_interact(source_type,item_id));

-- Aggregate only; no other user's rating row or identity is returned.
-- This non-exposed definer helper checks source visibility itself using
-- auth.uid(), including when the caller is the publication owner.
create function private.athlth_marketplace_stats(p_source text,p_id uuid)
returns table(download_count bigint,rating_count bigint,average_rating double precision)
language sql stable security definer set search_path=''
as $$
 select count(*) filter(where i.downloaded),count(i.rating),avg(i.rating)::double precision
 from public.athlth_marketplace_interactions i
 where i.source_type=p_source and i.item_id=p_id and (select auth.uid()) is not null and (
  private.athlth_marketplace_can_interact(p_source,p_id) or exists (
   select 1 from (
    select owner_id from public.athlth_library_publications where p_source='publication' and id=p_id
    union all select owner_id from public.social_training_plans where p_source='social_plan' and id=p_id
    union all select creator_id from public.exercise_marketplace where p_source='exercise' and id=p_id
    union all select owner_id from public.community_routes where p_source='community_route' and id=p_id
   ) own where own.owner_id=(select auth.uid())
  )
 );
$$;
revoke all on function private.athlth_marketplace_stats(text,uuid) from public,anon;
grant execute on function private.athlth_marketplace_stats(text,uuid) to authenticated;

create function public.record_athlth_marketplace_interaction(p_source text,p_id uuid,p_rating integer default null,p_download boolean default false)
returns void language plpgsql security invoker set search_path=''
as $$
begin
 if not private.athlth_marketplace_can_interact(p_source,p_id) or
    (p_rating is not null and p_rating not between 1 and 5) or
    (p_rating is null and not coalesce(p_download,false)) then
  raise exception 'Marketplace interaction not permitted' using errcode='42501';
 end if;
 insert into public.athlth_marketplace_interactions as i(source_type,item_id,user_id,rating,downloaded)
 values(p_source,p_id,(select auth.uid()),p_rating,coalesce(p_download,false))
 on conflict(source_type,item_id,user_id) do update
 set rating=coalesce(excluded.rating,i.rating),downloaded=i.downloaded or excluded.downloaded;
end;
$$;
revoke all on function public.record_athlth_marketplace_interaction(text,uuid,integer,boolean) from public,anon;
grant execute on function public.record_athlth_marketplace_interaction(text,uuid,integer,boolean) to authenticated;

create function public.search_athlth_library_marketplace_v2(
 p_kind text default 'all',p_scope text default 'all',p_query text default '',p_offset integer default 0,
 p_activity text default '',p_muscle text default '',p_sort text default 'name'
)
returns table(id uuid,owner_id uuid,kind text,source_type text,title text,summary text,creator_username text,visibility text,
 download_count bigint,rating_count bigint,average_rating double precision)
language sql stable security invoker set search_path=''
as $$
 with listings as (
  select x.id,x.owner_id,x.kind,'publication'::text source_type,x.title,x.summary,
   coalesce(p.username,'') creator_username,x.visibility,x.created_at,
   coalesce(x.activity_category,case when x.kind='recovery' then 'mobility' else '' end) activity,
   '{}'::text[] muscles
  from public.athlth_library_publications x left join public.profiles p on p.id=x.owner_id
  where p_kind in ('all',x.kind)
  union all
  select s.id,s.owner_id,'plan','social_plan',s.title,s.summary,coalesce(p.username,''),s.visibility,
   s.created_at,''::text,'{}'::text[]
  from public.social_training_plans s left join public.profiles p on p.id=s.owner_id
  where p_kind in ('all','plan') and s.copied_from_plan_id is null and not exists (
   select 1 from public.athlth_library_publications x where x.owner_id=s.owner_id and x.source_id=s.id and x.kind='plan')
  union all
  select e.id,e.creator_id,'exercise','exercise',e.exercise_name,
   concat_ws(' · ',nullif(array_to_string(e.primary_muscles,', '),''),nullif(array_to_string(e.equipment,', '),'')),
   e.creator_username,e.visibility,e.created_at,
   coalesce(e.activity_category,case when cardinality(e.primary_muscles)>0 then 'strength' else '' end),
   e.primary_muscles || e.secondary_muscles
  from public.exercise_marketplace e where p_kind in ('all','exercise')
  union all
  select r.id,r.owner_id,'route','community_route',r.title,
   round(r.distance_kilometers::numeric,1)::text||' km',coalesce(p.username,''),r.visibility,
   r.created_at,''::text,'{}'::text[]
  from public.community_routes r left join public.profiles p on p.id=r.owner_id
  where p_kind in ('all','route') and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 ), eligible as (
  select l.* from listings l where (select auth.uid()) is not null
   and l.visibility in ('public','friends') and (p_scope='all' or p_scope=l.visibility)
   and not private.is_blocked(l.owner_id)
   and (l.owner_id=(select auth.uid()) or l.visibility='public' or private.are_friends(l.owner_id))
   and (coalesce(p_query,'')='' or strpos(lower(l.title||' '||coalesce(l.summary,'')||' '||coalesce(l.creator_username,'')),lower(left(p_query,200)))>0)
   and (coalesce(p_activity,'')='' or lower(l.activity)=lower(p_activity))
   and (coalesce(p_muscle,'')='' or exists(select 1 from unnest(l.muscles) m where lower(m)=lower(p_muscle)))
 ), ranked as (
  select e.*,s.download_count,s.rating_count,s.average_rating from eligible e
  cross join lateral private.athlth_marketplace_stats(e.source_type,e.id) s
 )
 select r.id,r.owner_id,r.kind,r.source_type,r.title,r.summary,r.creator_username,r.visibility,
 r.download_count,r.rating_count,r.average_rating from ranked r
 order by case when p_sort='downloads' then r.download_count end desc nulls last,
  case when p_sort='newest' then r.created_at end desc nulls last,
  case when p_sort='rating' then r.average_rating end desc nulls last,
  case when p_sort='rating' then r.rating_count end desc nulls last,
  lower(r.title),r.source_type,r.id
 limit 50 offset greatest(0,least(coalesce(p_offset,0),1000000));
$$;
revoke all on function public.search_athlth_library_marketplace_v2(text,text,text,integer,text,text,text) from public,anon;
grant execute on function public.search_athlth_library_marketplace_v2(text,text,text,integer,text,text,text) to authenticated;

CREATE OR REPLACE FUNCTION public.search_athlth_route_library(p_query text DEFAULT ''::text, p_sort text DEFAULT 'Newest'::text, p_length integer DEFAULT 0, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_offset integer DEFAULT 0, p_friends_only boolean DEFAULT false, p_min_length double precision DEFAULT 0, p_max_length double precision DEFAULT 20)
 RETURNS TABLE(id uuid, owner_id uuid, title text, distance_kilometers double precision, elevation_gain_meters double precision, start_name text, end_name text, center_latitude double precision, center_longitude double precision, created_at timestamp with time zone, source_type text, visibility text, source_label text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
    with eligible as (
        select
            t.id,
            '00000000-0000-0000-0000-000000000001'::uuid as owner_id,
            t.name::text as title,
            t.distance_kilometers,
            t.elevation_gain_meters,
            t.reference::text as start_name,
            null::text as end_name,
            t.center_latitude,
            t.center_longitude,
            t.created_at,
            'public_trail'::text as source_type,
            'public'::text as visibility,
            t.source::text as source_label
        from public.public_trails t
        where t.distance_kilometers between 0.5 and 80
    ),
    filtered as (
        select *
        from eligible e
        where
            (coalesce(p_query, '') = '' or strpos(
               lower(e.title || ' ' || coalesce(e.start_name, '') || ' ' ||
                    coalesce(e.end_name, '')),
               lower(left(p_query,200))
            ) > 0)
            and case p_length
                when 1 then e.distance_kilometers < 3
                when 2 then e.distance_kilometers >= 3 and e.distance_kilometers < 5
                when 3 then e.distance_kilometers >= 5 and e.distance_kilometers < 10
                when 4 then e.distance_kilometers >= 10 and e.distance_kilometers < 20
                when 5 then e.distance_kilometers >= 20
                when 6 then e.distance_kilometers between
                    greatest(0,least(coalesce(p_min_length,0),coalesce(p_max_length,20)))
                    and greatest(coalesce(p_min_length,0),coalesce(p_max_length,20))
                else true end
    )
    select
        e.id, e.owner_id, e.title, e.distance_kilometers,
        e.elevation_gain_meters, e.start_name, e.end_name,
        e.center_latitude, e.center_longitude, e.created_at,
        e.source_type, e.visibility, e.source_label
    from filtered e
    order by
        case when p_sort = 'Nearest' and
            p_latitude between -90 and 90 and p_longitude between -180 and 180 then
            acos(least(1.0,greatest(-1.0,
                sin(radians(p_latitude)) * sin(radians(e.center_latitude)) +
                cos(radians(p_latitude)) * cos(radians(e.center_latitude)) *
                cos(radians(e.center_longitude - p_longitude))
            ))) end asc nulls last,
        case when p_sort = 'Newest' then e.created_at end desc nulls last,
        case when p_sort = 'Shortest' then e.distance_kilometers end asc nulls last,
        case when p_sort = 'Longest' then e.distance_kilometers end desc nulls last,
        case when p_sort = 'Least climbing' then e.elevation_gain_meters end asc nulls last,
        case when p_sort = 'Most climbing' then e.elevation_gain_meters end desc nulls last,
        lower(e.title) asc, e.source_type asc, e.id asc
    limit 50 offset greatest(0,least(coalesce(p_offset,0),1000000));
$function$
;

revoke all on function public.search_athlth_route_library(
  text,text,integer,double precision,double precision,integer,boolean,double precision,double precision
) from public, anon;
grant execute on function public.search_athlth_route_library(
  text,text,integer,double precision,double precision,integer,boolean,double precision,double precision
) to authenticated;
