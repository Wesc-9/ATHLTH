
-- Separate moderation from author-owned rows; a hidden item cannot be
-- republished by changing its original record's visibility.
create table public.athlth_marketplace_moderation (
 source_type text not null check(source_type in ('publication','social_plan','exercise','community_route')),
 item_id uuid not null,
 hidden boolean not null default true,
 moderator_id uuid not null references auth.users(id),
 updated_at timestamptz not null default now(),
 primary key(source_type,item_id)
);
alter table public.athlth_marketplace_moderation enable row level security;
revoke all on public.athlth_marketplace_moderation from public,anon,authenticated;
grant select,insert,update on public.athlth_marketplace_moderation to authenticated;
create policy marketplace_moderation_admin_read on public.athlth_marketplace_moderation for select to authenticated using((select private.is_app_admin()));
create policy marketplace_moderation_admin_insert on public.athlth_marketplace_moderation for insert to authenticated with check((select private.is_app_admin()) and moderator_id=(select auth.uid()));
create policy marketplace_moderation_admin_update on public.athlth_marketplace_moderation for update to authenticated using((select private.is_app_admin())) with check((select private.is_app_admin()) and moderator_id=(select auth.uid()));
create function private.athlth_marketplace_hidden(p_source text,p_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.athlth_marketplace_moderation m where m.source_type=p_source and m.item_id=p_id and m.hidden) $$;
revoke all on function private.athlth_marketplace_hidden(text,uuid) from public,anon;
grant execute on function private.athlth_marketplace_hidden(text,uuid) to authenticated;
-- Restrictive policies compose with all existing permissive read policies.
-- Owners can still manage their own original; other accounts cannot open it.
create policy marketplace_publication_guard on public.athlth_library_publications as restrictive for select to authenticated
 using(owner_id=(select auth.uid()) or (not private.is_blocked(owner_id) and not private.athlth_marketplace_hidden('publication',id)));
create policy marketplace_plan_guard on public.social_training_plans as restrictive for select to authenticated
 using(owner_id=(select auth.uid()) or (not private.is_blocked(owner_id) and not private.athlth_marketplace_hidden('social_plan',id)));
create policy marketplace_exercise_guard on public.exercise_marketplace as restrictive for select to authenticated
 using(creator_id=(select auth.uid()) or (not private.is_blocked(creator_id) and not private.athlth_marketplace_hidden('exercise',id)));
create policy marketplace_route_guard on public.community_routes as restrictive for select to authenticated
 using(owner_id=(select auth.uid()) or (not private.is_blocked(owner_id) and not private.athlth_marketplace_hidden('community_route',id)));

create table public.athlth_marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 source_type text not null check(source_type in ('publication','social_plan','exercise','community_route')),
 item_id uuid not null,
 reporter_id uuid not null references auth.users(id) on delete cascade,
 title text not null check(char_length(title) between 1 and 160),
 reason text not null check(reason in ('unsafe','inappropriate','incorrect','copyright','other')),
 status text not null default 'open' check(status in ('open','resolved')),
 created_at timestamptz not null default now(),
 unique(source_type,item_id,reporter_id)
);
alter table public.athlth_marketplace_reports enable row level security;
revoke all on public.athlth_marketplace_reports from public,anon,authenticated;
grant select,insert on public.athlth_marketplace_reports to authenticated;
grant update(status) on public.athlth_marketplace_reports to authenticated;
create policy marketplace_report_read on public.athlth_marketplace_reports for select to authenticated
 using(reporter_id=(select auth.uid()) or (select private.is_app_admin()));
create policy marketplace_report_create on public.athlth_marketplace_reports for insert to authenticated
 with check(reporter_id=(select auth.uid()) and status='open' and private.athlth_marketplace_can_interact(source_type,item_id));
create policy marketplace_report_review on public.athlth_marketplace_reports for update to authenticated
 using((select private.is_app_admin())) with check((select private.is_app_admin()));
create index marketplace_reports_status_idx on public.athlth_marketplace_reports(status,created_at desc);
alter table public.community_routes add column marketplace_shape text check(marketplace_shape in ('loop','oneWay','returnTrip'));
alter table public.athlth_marketplace_interactions add column first_download_at timestamptz;
create function private.athlth_marketplace_download_timestamp()
returns trigger language plpgsql set search_path='' as $$
begin
 if tg_op='UPDATE' then
  new.first_download_at=old.first_download_at;
  if not old.downloaded and new.downloaded then new.first_download_at=now(); end if;
 else
  new.first_download_at=case when new.downloaded then now() else null end;
 end if;
 return new;
end $$;
create trigger marketplace_download_timestamp before insert or update on public.athlth_marketplace_interactions
 for each row execute function private.athlth_marketplace_download_timestamp();
-- Existing downloads have no known timestamp; do not invent one.
create function private.athlth_marketplace_stats_v3(p_source text,p_id uuid)
returns table(download_count bigint,rating_count bigint,average_rating double precision,week_downloads bigint)
language sql stable security definer set search_path=''
as $$
 select s.download_count,s.rating_count,s.average_rating,
  case when private.athlth_marketplace_can_interact(p_source,p_id) or exists(
    select 1 from (
      select owner_id from public.athlth_library_publications where p_source='publication' and id=p_id
      union all select owner_id from public.social_training_plans where p_source='social_plan' and id=p_id
      union all select creator_id from public.exercise_marketplace where p_source='exercise' and id=p_id
      union all select owner_id from public.community_routes where p_source='community_route' and id=p_id
    ) own where own.owner_id=(select auth.uid())
  ) then (select count(*) from public.athlth_marketplace_interactions i where i.source_type=p_source and i.item_id=p_id and i.downloaded and i.first_download_at>=now()-interval '7 days') else 0 end
 from private.athlth_marketplace_stats(p_source,p_id) s
 where (select auth.uid()) is not null
$$;
revoke all on function private.athlth_marketplace_stats_v3(text,uuid) from public,anon;
grant execute on function private.athlth_marketplace_stats_v3(text,uuid) to authenticated;

create function public.search_athlth_library_marketplace_v3(
 p_kind text default 'all',p_scope text default 'all',p_query text default '',p_offset integer default 0,
 p_activity text default '',p_muscle text default '',p_sort text default 'name', p_creator uuid default null, p_length text default '', p_surface text default '', p_shape text default ''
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
  where p_kind in ('all','route')
 and (p_length='' or (p_length='short' and r.distance_kilometers<5) or (p_length='medium' and r.distance_kilometers>=5 and r.distance_kilometers<10) or (p_length='long' and r.distance_kilometers>=10))
 and (p_surface='' or (case when jsonb_typeof(r.surface_percentages->p_surface)='number' then (r.surface_percentages->>p_surface)::numeric else 0 end)>0)
 and (p_shape='' or coalesce(r.marketplace_shape,case when r.route_source like '%out_and_back%' then 'returnTrip' end)=p_shape)
 and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 ), eligible as (
  select l.* from listings l where (select auth.uid()) is not null
   and l.visibility in ('public','friends') and (p_creator is null or l.owner_id=p_creator) and not private.athlth_marketplace_hidden(l.source_type,l.id) and (p_scope='all' or p_scope=l.visibility)
   and not private.is_blocked(l.owner_id)
   and (l.owner_id=(select auth.uid()) or l.visibility='public' or private.are_friends(l.owner_id))
   and (coalesce(p_query,'')='' or strpos(lower(l.title||' '||coalesce(l.summary,'')||' '||coalesce(l.creator_username,'')),lower(left(p_query,200)))>0)
   and (coalesce(p_activity,'')='' or lower(l.activity)=lower(p_activity))
   and (coalesce(p_muscle,'')='' or exists(select 1 from unnest(l.muscles) m where lower(m)=lower(p_muscle)))
 ), ranked as (
  select e.*,s.download_count,s.rating_count,s.average_rating,s.week_downloads from eligible e
  cross join lateral private.athlth_marketplace_stats_v3(e.source_type,e.id) s
 )
 select r.id,r.owner_id,r.kind,r.source_type,r.title,r.summary,r.creator_username,r.visibility,
 r.download_count,r.rating_count,r.average_rating from ranked r
 order by case when p_sort='weekly' then r.week_downloads end desc nulls last,
  case when p_sort='downloads' then r.download_count end desc nulls last,
  case when p_sort='newest' then r.created_at end desc nulls last,
  case when p_sort='rating' then r.average_rating end desc nulls last,
  case when p_sort='rating' then r.rating_count end desc nulls last,
  lower(r.title),r.source_type,r.id
 limit 50 offset greatest(0,least(coalesce(p_offset,0),1000000));
$$;
revoke all on function public.search_athlth_library_marketplace_v3(text,text,text,integer,text,text,text,uuid,text,text,text) from public,anon;
grant execute on function public.search_athlth_library_marketplace_v3(text,text,text,integer,text,text,text,uuid,text,text,text) to authenticated;
