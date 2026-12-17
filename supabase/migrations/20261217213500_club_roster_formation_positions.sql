-- Persist formation positions without resetting consent when players swap slots.
alter table public.arena_club_match_roster add column slot integer;
with numbered as (
 select match_id,user_id,row_number() over(partition by match_id,club_id order by user_id)::integer n
 from public.arena_club_match_roster
)
update public.arena_club_match_roster r set slot=n.n
from numbered n where r.match_id=n.match_id and r.user_id=n.user_id;
alter table public.arena_club_match_roster alter column slot set not null;
alter table public.arena_club_match_roster add constraint arena_club_roster_slot_range check(slot between 1 and 20);
alter table public.arena_club_match_roster add constraint arena_club_roster_slot_unique
 unique(match_id,club_id,slot) deferrable initially deferred;

create or replace function public.arena_set_club_roster(p_match uuid,p_club uuid,p_users uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id) or not private.arena_club_can_select(p_club,v.exercise_id)
 or exists(select 1 from public.arena_club_match_locks l where l.match_id=p_match and l.club_id=p_club)
 or p_users is null or coalesce(array_ndims(p_users),1)<>1 or cardinality(p_users)>v.team_size
 or (select count(distinct u) from unnest(p_users) u)<>(select count(u) from unnest(p_users) u)
 or exists(select 1 from unnest(p_users) u where u is not null and not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=u))
 or exists(select 1 from public.arena_club_match_roster r where r.match_id=p_match and r.club_id<>p_club and r.user_id=any(p_users))
 then raise exception 'Invalid or locked roster'; end if;
 delete from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club
 and not exists(select 1 from unnest(p_users) u where u=r.user_id);
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot)
 select p_match,p_club,u,position::integer from unnest(p_users) with ordinality as s(u,position) where u is not null
 on conflict(match_id,user_id) do update set slot=excluded.slot;
end $$;
