
-- Own publication list includes pending/rejected content across all sources.
create function public.athlth_my_marketplace_publications()
returns table(id uuid,source_id uuid,kind text,source_type text,title text,visibility text,revision integer,status text)
language sql stable security invoker set search_path=''
as $$
 with items as (
 select p.id,p.source_id,p.kind,'publication'::text source_type,p.title,p.visibility,p.review_version
 from public.athlth_library_publications p where p.owner_id=(select auth.uid())
 union all select e.id,e.id,'exercise','exercise',e.exercise_name,e.visibility,e.review_version
 from public.exercise_marketplace e where e.creator_id=(select auth.uid())
 union all select r.id,r.id,'route','community_route',r.title,r.visibility,r.review_version
 from public.community_routes r where r.owner_id=(select auth.uid()) and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 union all select s.id,s.id,'plan','social_plan',s.title,s.visibility,s.review_version
 from public.social_training_plans s where s.owner_id=(select auth.uid()) and s.copied_from_plan_id is null
 )
 select i.id,i.source_id,i.kind,i.source_type,i.title,i.visibility,i.review_version,
 case when private.athlth_marketplace_hidden(i.source_type,i.id) then 'hidden' else coalesce(v.status,'pending') end
 from items i left join public.athlth_marketplace_review_versions v
 on v.source_type=i.source_type and v.item_id=i.id and v.revision=i.review_version
 where i.visibility in ('public','friends') order by lower(i.title),i.source_type,i.id
$$;
revoke all on function public.athlth_my_marketplace_publications() from public,anon;
grant execute on function public.athlth_my_marketplace_publications() to authenticated;
