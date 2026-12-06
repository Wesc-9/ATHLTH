create or replace function athlth_equipment_private.consensus(yes_count bigint,no_count bigint,yes_weight numeric,no_weight numeric) returns text
language sql immutable set search_path = '' as $$
 select case when yes_count>no_count then 'available' when no_count>yes_count then 'unavailable' else 'unknown' end
$$;
create or replace function athlth_equipment_private.summary(p_place_id text)
returns table(equipment_key text,yes_count bigint,no_count bigint,community_status text,my_status text)
language sql stable security definer set search_path = '' as $$
 with recent as (
 select v.equipment_key,
 count(*) filter(where v.status='available' and v.updated_at>=now()-interval '90 days') y,
 count(*) filter(where v.status='unavailable' and v.updated_at>=now()-interval '90 days') n,
 max(v.status) filter(where v.user_id=auth.uid() and v.updated_at>=now()-interval '90 days') mine
 from athlth_equipment_private.votes v where auth.uid() is not null and v.place_id=p_place_id group by v.equipment_key
 )
 select r.equipment_key,r.y,r.n,athlth_equipment_private.consensus(r.y,r.n,r.y::numeric,r.n::numeric),coalesce(r.mine,'unknown') from recent r where r.y+r.n>0 or r.mine is not null
$$;
