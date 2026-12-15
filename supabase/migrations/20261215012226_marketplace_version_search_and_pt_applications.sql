CREATE OR REPLACE FUNCTION public.search_athlth_library_marketplace_v6(p_kind text DEFAULT 'all'::text, p_scope text DEFAULT 'all'::text, p_query text DEFAULT ''::text, p_offset integer DEFAULT 0, p_activity text DEFAULT ''::text, p_muscle text DEFAULT ''::text, p_sort text DEFAULT 'name'::text, p_creator uuid DEFAULT NULL::uuid, p_length text DEFAULT ''::text, p_surface text DEFAULT ''::text, p_shape text DEFAULT ''::text, p_favorites boolean DEFAULT false, p_goal text DEFAULT ''::text, p_level text DEFAULT ''::text, p_duration text DEFAULT ''::text, p_updates boolean DEFAULT false, p_item uuid DEFAULT NULL, p_source text DEFAULT '')
 RETURNS TABLE(id uuid, owner_id uuid, kind text, source_type text, title text, summary text, creator_username text, visibility text, download_count bigint, rating_count bigint, average_rating double precision, has_update boolean, review_version integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with listings as (
  select x.id,x.owner_id,x.kind,'publication'::text source_type,x.title,x.summary,
   coalesce(p.username,'') creator_username,x.visibility,x.created_at,
   coalesce(x.activity_category,case when x.kind='recovery' then 'mobility' else '' end) activity,
   '{}'::text[] muscles, x.goal, x.level, x.duration_value, x.revision, x.review_version
  from public.athlth_library_publications x left join public.profiles p on p.id=x.owner_id
  where p_kind in ('all',x.kind)
  union all
  select s.id,s.owner_id,'plan','social_plan',s.title,s.summary,coalesce(p.username,''),s.visibility,
   s.created_at,''::text,'{}'::text[],null::text,null::text,null::integer,0,s.review_version
  from public.social_training_plans s left join public.profiles p on p.id=s.owner_id
  where p_kind in ('all','plan') and s.copied_from_plan_id is null and not exists (
   select 1 from public.athlth_library_publications x where x.owner_id=s.owner_id and x.source_id=s.id and x.kind='plan')
  union all
  select e.id,e.creator_id,'exercise','exercise',e.exercise_name,
   concat_ws(' · ',nullif(array_to_string(e.primary_muscles,', '),''),nullif(array_to_string(e.equipment,', '),'')),
   e.creator_username,e.visibility,e.created_at,
   coalesce(e.activity_category,case when cardinality(e.primary_muscles)>0 then 'strength' else '' end),
   e.primary_muscles || e.secondary_muscles,null::text,null::text,null::integer,0,e.review_version
  from public.exercise_marketplace e where p_kind in ('all','exercise')
  union all
  select r.id,r.owner_id,'route','community_route',r.title,
   round(r.distance_kilometers::numeric,1)::text||' km',coalesce(p.username,''),r.visibility,
   r.created_at,''::text,'{}'::text[],null::text,null::text,null::integer,0,r.review_version
  from public.community_routes r left join public.profiles p on p.id=r.owner_id
  where p_kind in ('all','route')
 and (p_length='' or (p_length='short' and r.distance_kilometers<5) or (p_length='medium' and r.distance_kilometers>=5 and r.distance_kilometers<10) or (p_length='long' and r.distance_kilometers>=10))
 and (p_surface='' or (case when jsonb_typeof(r.surface_percentages->p_surface)='number' then (r.surface_percentages->>p_surface)::numeric else 0 end)>0)
 and (p_shape='' or coalesce(r.marketplace_shape,case when r.route_source like '%out_and_back%' then 'returnTrip' end)=p_shape)
 and coalesce(lower(r.route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 ), eligible as (
  select l.*, (l.source_type='publication' and l.revision>0 and exists(select 1 from public.athlth_marketplace_interactions i where i.user_id=(select auth.uid()) and i.source_type=l.source_type and i.item_id=l.id and i.downloaded and i.downloaded_revision is not null and i.downloaded_revision<l.revision)) as has_update from listings l where (select auth.uid()) is not null
   and (not coalesce(p_favorites,false) or exists (select 1 from public.athlth_marketplace_favorites f where f.user_id=(select auth.uid()) and f.source_type=l.source_type and f.item_id=l.id))
   and (p_item is null or l.id=p_item) and (p_source='' or l.source_type=p_source) and private.marketplace_revision_approved(l.source_type,l.id,l.review_version)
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
 r.download_count,r.rating_count,r.average_rating,r.has_update,r.review_version from ranked r
 order by case when p_sort='weekly' then r.week_downloads end desc nulls last,
  case when p_sort='downloads' then r.download_count end desc nulls last,
  case when p_sort='newest' then r.created_at end desc nulls last,
  case when p_sort='rating' then r.average_rating end desc nulls last,
  case when p_sort='rating' then r.rating_count end desc nulls last,
  lower(r.title),r.source_type,r.id
 limit 50 offset greatest(0,least(coalesce(p_offset,0),1000000));
$function$
;
revoke all on function public.search_athlth_library_marketplace_v6(text,text,text,integer,text,text,text,uuid,text,text,text,boolean,text,text,text,boolean,uuid,text) from public,anon;
grant execute on function public.search_athlth_library_marketplace_v6(text,text,text,integer,text,text,text,uuid,text,text,text,boolean,text,text,text,boolean,uuid,text) to authenticated;

-- Identity and qualification evidence is private to applicant and reviewers.
create table public.athlth_pt_applications(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 legal_name text not null check(char_length(btrim(legal_name)) between 2 and 150),
 issuer text not null check(char_length(btrim(issuer)) between 2 and 200),
 qualification text not null check(char_length(btrim(qualification)) between 2 and 200),
 country text not null check(char_length(btrim(country)) between 2 and 100),
 credential_reference text not null check(char_length(btrim(credential_reference)) between 3 and 500),
 qualification_date date not null check(qualification_date<=current_date),
 age_confirmed boolean not null check(age_confirmed),
 conduct_confirmed boolean not null check(conduct_confirmed),
 status text not null default 'pending' check(status in ('pending','needs_information','approved','rejected','revoked')),
 identity_verified boolean not null default false,
 issuer_verified boolean not null default false,
 qualification_verified boolean not null default false,
 reviewer_id uuid references auth.users(id) on delete set null,
 reviewer_notes text check(char_length(reviewer_notes)<=2000),
 reviewed_at timestamptz,
 valid_until date,
 created_at timestamptz not null default now(),
 check(status<>'approved' or (identity_verified and issuer_verified and qualification_verified and reviewer_id is not null and reviewer_id<>user_id and reviewed_at is not null and valid_until is not null and char_length(btrim(coalesce(reviewer_notes,'')))>=10))
);
create unique index athlth_pt_active_application on public.athlth_pt_applications(user_id) where status in ('pending','needs_information','approved');
alter table public.athlth_pt_applications enable row level security;
revoke all on public.athlth_pt_applications from public,anon,authenticated;
grant select on public.athlth_pt_applications to authenticated;
grant insert(user_id,legal_name,issuer,qualification,country,credential_reference,qualification_date,age_confirmed,conduct_confirmed) on public.athlth_pt_applications to authenticated;
grant update(status,identity_verified,issuer_verified,qualification_verified,reviewer_id,reviewer_notes,reviewed_at,valid_until) on public.athlth_pt_applications to authenticated;
create policy pt_read on public.athlth_pt_applications for select to authenticated using(user_id=(select auth.uid()) or (select private.is_app_admin()));
create policy pt_apply on public.athlth_pt_applications for insert to authenticated with check(user_id=(select auth.uid()) and status='pending' and not identity_verified and not issuer_verified and not qualification_verified and reviewer_id is null);
create policy pt_review on public.athlth_pt_applications for update to authenticated using((select private.is_app_admin()) and user_id<>(select auth.uid())) with check((select private.is_app_admin()) and user_id<>(select auth.uid()) and reviewer_id=(select auth.uid()));

-- Reviews may only be written after a verified trainer/client relationship.
-- No general marketplace star rating is reused as a PT service rating.
create table public.athlth_pt_client_eligibility(
 trainer_id uuid not null references auth.users(id) on delete cascade,
 client_id uuid not null references auth.users(id) on delete cascade,
 verified_by uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(trainer_id,client_id), check(trainer_id<>client_id)
);
alter table public.athlth_pt_client_eligibility enable row level security;
revoke all on public.athlth_pt_client_eligibility from public,anon,authenticated;
grant select,insert,delete on public.athlth_pt_client_eligibility to authenticated;
create policy pt_eligible_read on public.athlth_pt_client_eligibility for select to authenticated using(client_id=(select auth.uid()) or (select private.is_app_admin()));
create policy pt_eligible_admin_insert on public.athlth_pt_client_eligibility for insert to authenticated with check((select private.is_app_admin()) and verified_by=(select auth.uid()));
create policy pt_eligible_admin_delete on public.athlth_pt_client_eligibility for delete to authenticated using((select private.is_app_admin()));
create table public.athlth_pt_ratings(
 trainer_id uuid not null, client_id uuid not null,
 stars smallint not null check(stars between 1 and 5),
 primary key(trainer_id,client_id),
 foreign key(trainer_id,client_id) references public.athlth_pt_client_eligibility(trainer_id,client_id) on delete cascade
);
alter table public.athlth_pt_ratings enable row level security;
revoke all on public.athlth_pt_ratings from public,anon,authenticated;
grant select,insert,update(stars) on public.athlth_pt_ratings to authenticated;
create policy pt_rating_read on public.athlth_pt_ratings for select to authenticated using(client_id=(select auth.uid()));
create policy pt_rating_insert on public.athlth_pt_ratings for insert to authenticated with check(client_id=(select auth.uid()) and trainer_id<>client_id and not private.is_blocked(trainer_id) and exists(select 1 from public.athlth_pt_client_eligibility e where e.trainer_id=athlth_pt_ratings.trainer_id and e.client_id=(select auth.uid())));
create policy pt_rating_update on public.athlth_pt_ratings for update to authenticated using(client_id=(select auth.uid())) with check(client_id=(select auth.uid()) and not private.is_blocked(trainer_id));

create function private.pt_public_badge(p_user uuid)
returns table(verified boolean,rating_count bigint,average_rating double precision)
language sql stable security definer set search_path=''
as $$
 select true,count(r.stars),avg(r.stars)::double precision
 from public.athlth_pt_ratings r where r.trainer_id=p_user
 having (select auth.uid()) is not null and not private.is_blocked(p_user) and exists(
 select 1 from public.athlth_pt_applications a where a.user_id=p_user and a.status='approved' and a.valid_until>=current_date)
$$;
revoke all on function private.pt_public_badge(uuid) from public,anon;
grant execute on function private.pt_public_badge(uuid) to authenticated;
create function public.athlth_pt_badge(p_user uuid)
returns table(verified boolean,rating_count bigint,average_rating double precision)
language sql stable security invoker set search_path=''
as $$ select b.* from private.pt_public_badge(p_user) b where p_user=(select auth.uid()) or exists(select 1 from public.social_profile_cards c where c.user_id=p_user) $$;
revoke all on function public.athlth_pt_badge(uuid) from public,anon;
grant execute on function public.athlth_pt_badge(uuid) to authenticated;
