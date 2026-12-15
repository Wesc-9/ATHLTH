
-- Marketplace publication review is independent of the author. A new
-- revision is invisible to other athletes until reviewed. Old publications
-- are queued too; no unreviewed historical content is grandfathered.
create table public.athlth_marketplace_review_versions (
 source_type text not null check(source_type in ('exercise','publication','social_plan','community_route')),
 item_id uuid not null,
 owner_id uuid not null references auth.users(id) on delete cascade,
 revision integer not null check(revision>0),
 content jsonb not null,
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 reviewer_id uuid references auth.users(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 primary key(source_type,item_id,revision)
);
alter table public.athlth_marketplace_review_versions enable row level security;
revoke all on public.athlth_marketplace_review_versions from public,anon,authenticated;
grant select on public.athlth_marketplace_review_versions to authenticated;
grant update(status,reviewer_id,reviewed_at) on public.athlth_marketplace_review_versions to authenticated;
create policy review_admin_update on public.athlth_marketplace_review_versions for update to authenticated
 using((select private.is_app_admin()) and owner_id<>(select auth.uid()))
 with check((select private.is_app_admin()) and owner_id<>(select auth.uid()) and reviewer_id=(select auth.uid()) and status in ('approved','rejected') and reviewed_at is not null);
create index review_queue_status_idx on public.athlth_marketplace_review_versions(status,created_at);

alter table public.exercise_marketplace add column review_version integer not null default 1;
alter table public.athlth_library_publications add column review_version integer not null default 1;
alter table public.social_training_plans add column review_version integer not null default 1;
alter table public.community_routes add column review_version integer not null default 1;

create function private.marketplace_review_snapshot(p_row jsonb)
returns jsonb language sql immutable set search_path=''
as $$ select p_row - array['review_version','created_at','updated_at','published_at','name_key','revision','version']::text[] $$;

create function private.marketplace_review_revision()
returns trigger language plpgsql security definer set search_path=''
as $$
declare old_revision integer;
begin
 if tg_op='UPDATE' then
   new.review_version=old.review_version;
   if private.marketplace_review_snapshot(to_jsonb(new)) is distinct from private.marketplace_review_snapshot(to_jsonb(old)) then
     new.review_version=old.review_version+1;
   end if;
 else
   select coalesce(max(v.revision),0) into old_revision from public.athlth_marketplace_review_versions v where v.source_type=tg_argv[0] and v.item_id=new.id;
   new.review_version=old_revision+1;
 end if;
 return new;
end $$;
create function private.marketplace_review_enqueue()
returns trigger language plpgsql security definer set search_path=''
as $$
declare payload jsonb:=to_jsonb(new); author uuid;
begin
 if new.visibility not in ('public','friends') then return new; end if;
 if tg_op='UPDATE' and new.review_version=old.review_version then return new; end if;
 author=coalesce((payload->>'owner_id')::uuid,(payload->>'creator_id')::uuid);
 insert into public.athlth_marketplace_review_versions(source_type,item_id,owner_id,revision,content)
 values(tg_argv[0],new.id,author,new.review_version,payload)
 on conflict(source_type,item_id,revision) do nothing;
 return new;
end $$;
create trigger zz_marketplace_review_revision before insert or update on public.exercise_marketplace for each row execute function private.marketplace_review_revision('exercise');
create trigger zz_marketplace_review_enqueue after insert or update on public.exercise_marketplace for each row execute function private.marketplace_review_enqueue('exercise');
create trigger zz_marketplace_review_revision before insert or update on public.athlth_library_publications for each row execute function private.marketplace_review_revision('publication');
create trigger zz_marketplace_review_enqueue after insert or update on public.athlth_library_publications for each row execute function private.marketplace_review_enqueue('publication');
create trigger zz_marketplace_review_revision before insert or update on public.social_training_plans for each row execute function private.marketplace_review_revision('social_plan');
create trigger zz_marketplace_review_enqueue after insert or update on public.social_training_plans for each row execute function private.marketplace_review_enqueue('social_plan');
create trigger zz_marketplace_review_revision before insert or update on public.community_routes for each row execute function private.marketplace_review_revision('community_route');
create trigger zz_marketplace_review_enqueue after insert or update on public.community_routes for each row execute function private.marketplace_review_enqueue('community_route');

insert into public.athlth_marketplace_review_versions(source_type,item_id,owner_id,revision,content)
 select 'exercise',id,creator_id,review_version,to_jsonb(e) from public.exercise_marketplace e where visibility in ('public','friends')
 union all select 'publication',id,owner_id,review_version,to_jsonb(p) from public.athlth_library_publications p where visibility in ('public','friends')
 union all select 'social_plan',id,owner_id,review_version,to_jsonb(s) from public.social_training_plans s where visibility in ('public','friends')
 union all select 'community_route',id,owner_id,review_version,to_jsonb(r) from public.community_routes r where visibility in ('public','friends');

create function private.marketplace_revision_approved(p_source text,p_id uuid,p_revision integer)
returns boolean language sql stable security definer set search_path=''
as $$ select (select auth.uid()) is not null and exists (
 select 1 from public.athlth_marketplace_review_versions v
 where v.source_type=p_source and v.item_id=p_id and v.revision=p_revision and v.status='approved'
) $$;
revoke all on function private.marketplace_revision_approved(text,uuid,integer) from public,anon;
grant execute on function private.marketplace_revision_approved(text,uuid,integer) to authenticated;
create policy marketplace_review_guard on public.exercise_marketplace as restrictive for select to authenticated using(creator_id=(select auth.uid()) or private.marketplace_revision_approved('exercise',id,review_version));
create policy marketplace_review_guard on public.athlth_library_publications as restrictive for select to authenticated using(owner_id=(select auth.uid()) or private.marketplace_revision_approved('publication',id,review_version));
create policy marketplace_review_guard on public.social_training_plans as restrictive for select to authenticated using(owner_id=(select auth.uid()) or private.marketplace_revision_approved('social_plan',id,review_version));
create policy marketplace_review_guard on public.community_routes as restrictive for select to authenticated using(owner_id=(select auth.uid()) or private.marketplace_revision_approved('community_route',id,review_version));

-- Exercise histories can be opened only while the current original is
-- accessible under its existing privacy, block and moderation policies.
create policy review_read on public.athlth_marketplace_review_versions for select to authenticated using(
 owner_id=(select auth.uid()) or (select private.is_app_admin()) or
 (source_type='exercise' and status='approved' and exists(
  select 1 from public.exercise_marketplace e where e.id=item_id and e.creator_id=owner_id and e.visibility in ('public','friends')
 ))
);
create or replace function private.can_view_training_plan(plan_uuid uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select (select auth.uid()) is not null and exists(
  select 1 from public.social_training_plans p where p.id=plan_uuid and (
   p.owner_id=(select auth.uid()) or (
    not private.is_blocked(p.owner_id) and not private.athlth_marketplace_hidden('social_plan',p.id)
    and private.marketplace_revision_approved('social_plan',p.id,p.review_version)
    and (p.visibility='public' or (p.visibility='friends' and private.are_friends(p.owner_id)))
   )
  )
 );
$$;
-- The client sees the revision using an RLS-protected join, no body payload.
create function public.marketplace_exercise_revisions(p_ids uuid[])
returns table(id uuid,review_version integer)
language sql stable security invoker set search_path=''
as $$ select e.id,e.review_version from public.exercise_marketplace e where e.id=any(p_ids) and cardinality(p_ids)<=50 $$;
revoke all on function public.marketplace_exercise_revisions(uuid[]) from public,anon;
grant execute on function public.marketplace_exercise_revisions(uuid[]) to authenticated;
