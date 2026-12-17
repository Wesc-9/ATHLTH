-- Voluntary match availability. Suggested lineups use consent and team
-- continuity, never private workouts, health metrics or inferred fitness.
create table public.arena_club_match_availability (
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(match_id,user_id)
);
alter table public.arena_club_match_availability enable row level security;
revoke all on public.arena_club_match_availability from public,anon,authenticated;
grant select on public.arena_club_match_availability to authenticated;
create policy club_availability_read on public.arena_club_match_availability for select to authenticated using(
 user_id=(select auth.uid()) or private.can_manage_community_group(club_id)
 or exists(select 1 from public.community_group_captains c join public.community_group_members m
 on m.group_id=c.group_id and m.user_id=c.user_id
 where c.group_id=arena_club_match_availability.club_id and c.user_id=(select auth.uid())
 and c.starts_at<=now() and (c.ends_at is null or c.ends_at>now())
 and (c.exercise_id is null or c.exercise_id=(select p.exercise_id from public.arena_club_match_proposals p where p.id=arena_club_match_availability.match_id)))
);
create function public.arena_set_club_availability(p_match uuid,p_club uuid,p_available boolean)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or auth.uid() is null or p_available is null or v.status<>'accepted' or now()>=v.starts_at
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or exists(select 1 from public.arena_club_match_locks l where l.match_id=p_match and l.club_id=p_club)
 or not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=auth.uid())
 or exists(select 1 from public.arena_club_match_roster r where r.match_id=p_match and r.user_id=auth.uid() and r.club_id<>p_club)
 then raise exception 'Availability cannot be changed'; end if;
 if p_available then
  if exists(select 1 from public.arena_club_match_availability a where a.match_id=p_match and a.user_id=auth.uid() and a.club_id<>p_club)
   then raise exception 'Remove availability for the other club first'; end if;
  insert into public.arena_club_match_availability(match_id,club_id,user_id)
   values(p_match,p_club,auth.uid()) on conflict(match_id,user_id) do nothing;
 else
  delete from public.arena_club_match_availability a where a.match_id=p_match and a.club_id=p_club and a.user_id=auth.uid();
 end if;
end $$;
create function public.arena_suggest_club_lineup(p_match uuid,p_club uuid)
returns table(user_id uuid,slot integer)
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id)
 then raise exception 'Not authorized'; end if;
 return query with eligible as (
  select a.user_id,a.created_at,
  (select count(*) from public.arena_club_match_roster r
    join public.arena_club_match_proposals p on p.id=r.match_id
    join public.arena_club_match_locks l on l.match_id=r.match_id and l.club_id=r.club_id
    where r.user_id=a.user_id and r.club_id=p_club and r.response='accepted'
    and p.status='accepted' and p.starts_at<v.starts_at
    and p.exercise_id is not distinct from v.exercise_id and p.metric=v.metric
    and p.starts_at>=v.starts_at-interval '180 days') continuity
  from public.arena_club_match_availability a
  where a.match_id=p_match and a.club_id=p_club
  and exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=a.user_id)
  and not exists(select 1 from public.arena_club_match_roster r where r.match_id=p_match and r.user_id=a.user_id
   and (r.club_id<>p_club or r.response='declined'))
 ), ordered as (
  select e.user_id,row_number() over(order by e.continuity desc,e.created_at,e.user_id)::integer position
  from eligible e
 )
 select o.user_id,o.position from ordered o where o.position<=v.team_size order by o.position;
end $$;
revoke all on function public.arena_set_club_availability(uuid,uuid,boolean),public.arena_suggest_club_lineup(uuid,uuid)
 from public,anon,authenticated;
grant execute on function public.arena_set_club_availability(uuid,uuid,boolean),public.arena_suggest_club_lineup(uuid,uuid) to authenticated;
