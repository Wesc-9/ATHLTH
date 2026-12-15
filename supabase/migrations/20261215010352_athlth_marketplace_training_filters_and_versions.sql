
alter table public.athlth_library_publications
 add column goal text check(goal in ('fitness','strength','hypertrophy','endurance','mobility','recovery')),
 add column level text check(level in ('beginner','intermediate','advanced')),
 add column duration_value integer check(duration_value>0 and duration_value<=10080),
 add column revision integer not null default 1 check(revision>0);
alter table public.athlth_marketplace_interactions add column downloaded_revision integer;
create function private.athlth_marketplace_revision()
returns trigger language plpgsql set search_path='' as $$
begin
 if tg_op='INSERT' then new.revision=1;
 else
  new.revision=old.revision;
  if new.payload is distinct from old.payload then new.revision=old.revision+1; end if;
 end if;
 return new;
end $$;
create trigger marketplace_publication_revision before insert or update on public.athlth_library_publications
 for each row execute function private.athlth_marketplace_revision();
-- Legacy downloads have an unknown imported revision; don't pretend that
-- they downloaded the latest. Only new successful imports record revisions.
create or replace function public.record_athlth_marketplace_interaction(p_source text,p_id uuid,p_rating integer default null,p_download boolean default false)
returns void language plpgsql security invoker set search_path=''
as $$
declare current_revision integer;
begin
 if not private.athlth_marketplace_can_interact(p_source,p_id) or
    (p_rating is not null and p_rating not between 1 and 5) or
    (p_rating is null and not coalesce(p_download,false)) then
  raise exception 'Marketplace interaction not permitted' using errcode='42501';
 end if;
 if p_source='publication' and p_download then
   select x.revision into current_revision from public.athlth_library_publications x where x.id=p_id;
 end if;
 insert into public.athlth_marketplace_interactions as i(source_type,item_id,user_id,rating,downloaded,downloaded_revision)
 values(p_source,p_id,(select auth.uid()),p_rating,coalesce(p_download,false),current_revision)
 on conflict(source_type,item_id,user_id) do update
 set rating=coalesce(excluded.rating,i.rating),downloaded=i.downloaded or excluded.downloaded,
 downloaded_revision=coalesce(excluded.downloaded_revision,i.downloaded_revision);
end;
$$;

create function public.search_athlth_library_marketplace_v5(
 p_kind text default 'all',p_scope text default 'all',p_query text default '',p_offset integer default 0,
 p_activity text default '',p_muscle text default '',p_sort text default 'name', p_creator uuid default null, p_length text default '', p_surface text default '', p_shape text default '', p_favorites boolean default false, p_goal text default '', p_level text default '', p_duration text default '', p_updates boolean default false
)
returns table(id uuid,owner_id uuid,kind text,source_type text,title text,summary text,creator_username text,visibility text,
 download_count bigint,rating_count bigint,average_rating double precision, has_update boolean)
language sql stable security invoker set search_path=''
as $$
 with listings as (
  select x.id,x.owner_id,x.kind,'publication'::text source_type,x.title,x.summary,
   coalesce(p.username,'') creator_username,x.visibility,x.created_at,
   coalesce(x.activity_category,case when x.kind='recovery' then 'mobility' else '' end) activity,
   '{}'::text[] muscles, x.goal, x.level, x.duration_value, x.revision
  from public.athlth_library_publications x left join public.profiles p on p.id=x.owner_id
  where p_kind in ('all',x.kind)
  union all
  select s.id,s.owner_id,'plan','social_plan',s.title,s.summary,coalesce(p.username,''),s.visibility,
   s.created_at,''::text,'{}'::text[],null::text,null::text,null::integer,0
  from public.social_training_plans s left join public.profiles p on p.id=s.owner_id
  where p_kind in ('all','plan') and s.copied_from_plan_id is null and not exists (
   select 1 from public.athlth_library_publications x where x.owner_id=s.owner_id and x.source_id=s.id and x.kind='plan')
  union all
  select e.id,e.creator_id,'exercise','exercise',e.exercise_name,
   concat_ws(' · ',nullif(array_to_string(e.primary_muscles,', '),''),nullif(array_to_string(e.equipment,', '),'')),
   e.creator_username,e.visibility,e.created_at,
   coalesce(e.activity_category,case when cardinality(e.primary_muscles)>0 then 'strength' else '' end),
   e.primary_muscles || e.secondary_muscles,null::text,null::text,null::integer,0
  from public.exercise_marketplace e where p_kind in ('all','exercise')
  union all
  select r.id,r.owner_id,'route','community_route',r.title,
   round(r.distance_kilometers::numeric,1)::text||' km',coalesce(p.username,''),r.visibility,
   r.created_at,''::text,'{}'::text[],null::text,null::text,null::integer,0
  from public.community_routes r left join public.profiles p on p.id=r.owner_id
  where p_kind in ('all','route')
 and (p_length='' or (p_length='short' and r.distance_kilometers<5) or (p_length='medium' and r.distance_kilometers>=5 and r.distance_kilometers<10) or (p_length='long' and r.distance_kilometers>=10))
 and (p_surface='' or (case when jsonb_typeof(r.surface_percentages->p_surface)='number' then (r.surface_percentages->>p_surface)::numeric else 0 end)>0)
 and (p_shape='' or coalesce(r.marketplace_shape,case when r.route_source like '%out_and_back%' then 'returnTrip' end)=p_shape)
 and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 ), eligible as (
  select l.*, (l.source_type='publication' and l.revision>0 and exists(select 1 from public.athlth_marketplace_interactions i where i.user_id=(select auth.uid()) and i.source_type=l.source_type and i.item_id=l.id and i.downloaded and i.downloaded_revision is not null and i.downloaded_revision<l.revision)) as has_update from listings l where (select auth.uid()) is not null
   and (not coalesce(p_favorites,false) or exists (select 1 from public.athlth_marketplace_favorites f where f.user_id=(select auth.uid()) and f.source_type=l.source_type and f.item_id=l.id))
   and l.visibility in ('public','friends') and (p_creator is null or l.owner_id=p_creator) and not private.athlth_marketplace_hidden(l.source_type,l.id) and (p_scope='all' or p_scope=l.visibility)
   and not private.is_blocked(l.owner_id)
   and (l.owner_id=(select auth.uid()) or l.visibility='public' or private.are_friends(l.owner_id))
   and (coalesce(p_query,'')='' or strpos(lower(l.title||' '||coalesce(l.summary,'')||' '||coalesce(l.creator_username,'')),lower(left(p_query,200)))>0)
   and (p_goal='' or l.goal=p_goal) and (p_level='' or l.level=p_level)
   and (p_duration='' or (l.kind='plan' and ((p_duration='short' and l.duration_value<=4) or (p_duration='medium' and l.duration_value between 5 and 8) or (p_duration='long' and l.duration_value>8))) or (l.kind in ('workout','recovery') and ((p_duration='short' and l.duration_value<30) or (p_duration='medium' and l.duration_value between 30 and 60) or (p_duration='long' and l.duration_value>60))))
   and (coalesce(p_activity,'')='' or lower(l.activity)=lower(p_activity))
   and (coalesce(p_muscle,'')='' or exists(select 1 from unnest(l.muscles) m where lower(m)=lower(p_muscle)))
 ), ranked as (
  select e.*,s.download_count,s.rating_count,s.average_rating,s.week_downloads from eligible e
  cross join lateral private.athlth_marketplace_stats_v3(e.source_type,e.id) s
  where not coalesce(p_updates,false) or e.has_update
 )
 select r.id,r.owner_id,r.kind,r.source_type,r.title,r.summary,r.creator_username,r.visibility,
 r.download_count,r.rating_count,r.average_rating,r.has_update from ranked r
 order by case when p_sort='weekly' then r.week_downloads end desc nulls last,
  case when p_sort='downloads' then r.download_count end desc nulls last,
  case when p_sort='newest' then r.created_at end desc nulls last,
  case when p_sort='rating' then r.average_rating end desc nulls last,
  case when p_sort='rating' then r.rating_count end desc nulls last,
  lower(r.title),r.source_type,r.id
 limit 50 offset greatest(0,least(coalesce(p_offset,0),1000000));
$$;
revoke all on function public.search_athlth_library_marketplace_v5(text,text,text,integer,text,text,text,uuid,text,text,text,boolean,text,text,text,boolean) from public,anon;
grant execute on function public.search_athlth_library_marketplace_v5(text,text,text,integer,text,text,text,uuid,text,text,text,boolean,text,text,text,boolean) to authenticated;
