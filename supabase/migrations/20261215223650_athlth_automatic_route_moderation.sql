alter table public.athlth_marketplace_review_versions
 add column auto_review_state text not null default 'queued'
   check (auto_review_state in ('queued','processing','retry','manual_review','approved')),
 add column auto_review_attempted_at timestamptz,
 add column auto_review_provider text;

-- The worker is the only automated reviewer; clients cannot update these fields.
create function public.athlth_route_worker_authorized(p_token text)
returns boolean language sql stable security definer set search_path=''
as $$ select length(p_token)=64 and exists (
 select 1 from vault.decrypted_secrets s where s.name='athlth_route_worker_token'
 and s.decrypted_secret=p_token
) $$;
revoke all on function public.athlth_route_worker_authorized(text) from public,anon,authenticated;
grant execute on function public.athlth_route_worker_authorized(text) to service_role;

create function public.athlth_claim_route_reviews()
returns table(item_id uuid, revision integer, content jsonb)
language sql volatile security invoker set search_path=''
as $$
 with due as (
   select v.item_id,v.revision from public.athlth_marketplace_review_versions v
   join public.community_routes r on r.id=v.item_id and r.review_version=v.revision
   and r.owner_id=v.owner_id
   where v.source_type='community_route' and v.status='pending'
   and r.visibility in ('public','friends')
   and (v.auto_review_state='queued' or
       (v.auto_review_state in ('retry','processing') and
        v.auto_review_attempted_at < now()-interval '10 minutes'))
   order by v.created_at
   limit 8 for update of v skip locked
 )
 update public.athlth_marketplace_review_versions v
 set auto_review_state='processing',auto_review_attempted_at=now()
 from due d where v.source_type='community_route' and v.item_id=d.item_id
 and v.revision=d.revision and v.status='pending'
 returning v.item_id,v.revision,v.content
$$;
revoke all on function public.athlth_claim_route_reviews() from public,anon,authenticated;
grant execute on function public.athlth_claim_route_reviews() to service_role;

create function private.athlth_dispatch_route_reviews()
returns bigint language plpgsql security invoker set search_path=''
as $$
declare endpoint text; token text; request_id bigint;
begin
 if not exists (
 select 1 from public.athlth_marketplace_review_versions v
 join public.community_routes r on r.id=v.item_id and r.review_version=v.revision
 where v.source_type='community_route' and v.status='pending'
 and r.visibility in ('public','friends')
 and (v.auto_review_state='queued' or (v.auto_review_state in ('processing','retry')
 and v.auto_review_attempted_at < now()-interval '10 minutes'))
 ) then return null; end if;
 select decrypted_secret into endpoint from vault.decrypted_secrets where name='athlth_route_worker_url';
 select decrypted_secret into token from vault.decrypted_secrets where name='athlth_route_worker_token';
 if endpoint is null or token is null then return null; end if;
 select net.http_post(url:=endpoint,headers:=jsonb_build_object('Content-Type','application/json',
 'x-athlth-worker-token',token),body:='{}'::jsonb,timeout_milliseconds:=45000) into request_id;
 return request_id;
end $$;
revoke all on function private.athlth_dispatch_route_reviews() from public,anon,authenticated,service_role;

-- No credentials in migrations; production Vault configuration is separate.
select cron.schedule('athlth-route-moderation','*/2 * * * *','select private.athlth_dispatch_route_reviews()');
