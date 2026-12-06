create schema if not exists athlth_equipment_private;
revoke all on schema athlth_equipment_private from public, anon, authenticated;
grant usage on schema athlth_equipment_private to authenticated;
create table athlth_equipment_private.votes (
  user_id uuid not null references auth.users(id) on delete cascade,
  place_id text not null check (length(place_id) between 1 and 512),
  equipment_key text not null check (equipment_key in ('manualer','vektstang','vektskiver','knebøystativ','treningsbenk','kabelapparat','smith-maskin','beinpress','nedtrekk','pull-up-stang','kettlebells','treningsstrikk','tredemølle','romaskin','spinningsykkel','ellipsemaskin','trappemaskin','treningstau','medisinball')),
  status text not null check (status in ('available','unavailable','unknown')),
  updated_at timestamptz not null default now(),
  primary key (user_id,place_id,equipment_key)
);
alter table athlth_equipment_private.votes enable row level security;
revoke all on athlth_equipment_private.votes from public, anon, authenticated;
create index explore_equipment_place_recent on athlth_equipment_private.votes(place_id,updated_at);
create index explore_equipment_voter_recent on athlth_equipment_private.votes(user_id,updated_at);
create function athlth_equipment_private.consensus(yes_count bigint,no_count bigint,yes_weight numeric,no_weight numeric) returns text
language sql immutable set search_path = '' as $$
 select case when yes_count+no_count=0 then 'unknown'
 when yes_count>=3 and yes_weight >= 0.8*(yes_weight+no_weight) then 'available'
 when no_count>=3 and no_weight >= 0.8*(yes_weight+no_weight) then 'unavailable'
 when yes_count+no_count>=3 then 'uncertain' else 'unconfirmed' end
$$;
create function athlth_equipment_private.submit(p_place_id text,p_equipment_key text,p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); previous_at timestamptz; previous_status text;
begin
 if uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text, 0));
 select v.updated_at,v.status into previous_at,previous_status from athlth_equipment_private.votes v where v.user_id=uid and v.place_id=p_place_id and v.equipment_key=p_equipment_key;
 if previous_status=p_status and previous_at > now()-interval '1 day' then return; end if;
 if previous_at > now()-interval '1 minute' then raise exception 'Wait before changing this vote again'; end if;
 if (select count(*) from athlth_equipment_private.votes v where v.user_id=uid and v.updated_at>now()-interval '1 hour')>=60 then raise exception 'Hourly contribution limit reached'; end if;
 insert into athlth_equipment_private.votes(user_id,place_id,equipment_key,status,updated_at)
 values(uid,p_place_id,p_equipment_key,p_status,now())
 on conflict(user_id,place_id,equipment_key) do update set status=excluded.status,updated_at=now();
end $$;
create function athlth_equipment_private.summary(p_place_id text)
returns table(equipment_key text,yes_count bigint,no_count bigint,community_status text,my_status text)
language sql stable security definer set search_path = '' as $$
 with recent as (
 select v.equipment_key,
 count(*) filter(where v.status='available' and v.updated_at>=now()-interval '180 days') y,
 count(*) filter(where v.status='unavailable' and v.updated_at>=now()-interval '180 days') n,
 coalesce(sum(case when v.status='available' and v.updated_at>=now()-interval '180 days' then case when v.updated_at>=now()-interval '90 days' then 1.0 else 0.5 end else 0 end),0) yw,
 coalesce(sum(case when v.status='unavailable' and v.updated_at>=now()-interval '180 days' then case when v.updated_at>=now()-interval '90 days' then 1.0 else 0.5 end else 0 end),0) nw,
 max(v.status) filter(where v.user_id=auth.uid() and v.updated_at>=now()-interval '180 days') mine
 from athlth_equipment_private.votes v where auth.uid() is not null and v.place_id=p_place_id group by v.equipment_key
 )
 select r.equipment_key,r.y,r.n,athlth_equipment_private.consensus(r.y,r.n,r.yw,r.nw),coalesce(r.mine,'unknown') from recent r where r.y+r.n>0 or r.mine is not null
$$;
create function public.submit_explore_equipment_vote(p_place_id text,p_equipment_key text,p_status text) returns void language sql security invoker set search_path = '' as $$ select athlth_equipment_private.submit(p_place_id,p_equipment_key,p_status) $$;
create function public.explore_equipment_summary(p_place_id text) returns table(equipment_key text,yes_count bigint,no_count bigint,community_status text,my_status text) language sql stable security invoker set search_path = '' as $$ select * from athlth_equipment_private.summary(p_place_id) $$;
revoke all on all functions in schema athlth_equipment_private from public, anon, authenticated;
grant execute on function athlth_equipment_private.submit(text,text,text), athlth_equipment_private.summary(text) to authenticated;
revoke all on function public.submit_explore_equipment_vote(text,text,text),public.explore_equipment_summary(text) from public,anon,authenticated;
grant execute on function public.submit_explore_equipment_vote(text,text,text),public.explore_equipment_summary(text) to authenticated;
