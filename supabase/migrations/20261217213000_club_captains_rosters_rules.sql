-- Club captains, agreed scoring and consenting rosters. No new result submission path.
alter table public.arena_club_match_proposals
 add column aggregation text not null default 'average' check (aggregation in ('average','total','best')),
 add column metric text not null default 'repetitions' check (metric in ('time','repetitions','distance','weight')),
 add column team_size integer not null default 3 check(team_size between 2 and 20),
 add column exercise_id uuid references public.exercise_catalog(id) on delete restrict;
grant select (aggregation,metric,team_size,exercise_id) on public.arena_club_match_proposals to authenticated;

create table public.community_group_captains (
 id uuid primary key default gen_random_uuid(),
 group_id uuid not null references public.community_groups(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 exercise_id uuid references public.exercise_catalog(id) on delete cascade,
 starts_at timestamptz not null default now(),
 ends_at timestamptz,
 check(ends_at is null or ends_at>starts_at)
);
create index community_group_captains_group_idx on public.community_group_captains(group_id,starts_at);
alter table public.community_group_captains enable row level security;
revoke all on public.community_group_captains from public,anon,authenticated;
grant select on public.community_group_captains to authenticated;
create policy community_group_captains_member_read on public.community_group_captains for select to authenticated
using (private.can_manage_community_group(group_id) or exists(
 select 1 from public.community_group_members m where m.group_id=community_group_captains.group_id and m.user_id=(select auth.uid())));

create function public.community_set_captain(p_club uuid,p_user uuid,p_exercise uuid,p_starts timestamptz,p_ends timestamptz)
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(private.can_manage_community_group(p_club),false)
 or not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=p_user)
 or p_starts is null or (p_ends is not null and p_ends<=p_starts)
 or (p_exercise is not null and not exists(select 1 from public.exercise_catalog e where e.id=p_exercise and e.is_published))
 then raise exception 'Invalid captain assignment'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('captain:'||p_club::text,0));
 if exists(select 1 from public.community_group_captains c where c.group_id=p_club
 and c.exercise_id is not distinct from p_exercise
 and tstzrange(c.starts_at,c.ends_at,'[)') && tstzrange(p_starts,p_ends,'[)'))
 then raise exception 'Captain periods overlap'; end if;
 insert into public.community_group_captains(group_id,user_id,exercise_id,starts_at,ends_at)
 values(p_club,p_user,p_exercise,p_starts,p_ends);
end $$;

create function public.community_remove_captain(p_assignment uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v_group uuid;
begin
 select group_id into v_group from public.community_group_captains where id=p_assignment for update;
 if auth.uid() is null or v_group is null or not coalesce(private.can_manage_community_group(v_group),false)
 then raise exception 'Administrator required'; end if;
 delete from public.community_group_captains where id=p_assignment;
end $$;

create function public.arena_propose_club_match_v2(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if p_aggregation is null or p_aggregation not in ('average','total','best')
 or p_metric is null or p_metric not in ('time','repetitions','distance','weight')
 or p_team_size is null or p_team_size not between 2 and 20
 or (p_exercise is not null and not exists(select 1 from public.exercise_catalog e where e.id=p_exercise and e.is_published))
 then raise exception 'Invalid team rules'; end if;
 v_id:=public.arena_propose_club_match(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at);
 update public.arena_club_match_proposals set aggregation=p_aggregation,metric=p_metric,team_size=p_team_size,exercise_id=p_exercise where id=v_id;
 return v_id;
end $$;

create table public.arena_club_match_roster (
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 response text not null default 'invited' check(response in ('invited','accepted','declined')),
 primary key(match_id,user_id)
);
create table public.arena_club_match_locks (
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 locked_at timestamptz not null default now(),
 primary key(match_id,club_id)
);
alter table public.arena_club_match_roster enable row level security;
alter table public.arena_club_match_locks enable row level security;
revoke all on public.arena_club_match_roster,public.arena_club_match_locks from public,anon,authenticated;
grant select on public.arena_club_match_roster,public.arena_club_match_locks to authenticated;
create policy arena_club_roster_read on public.arena_club_match_roster for select to authenticated using(
 user_id=(select auth.uid()) or private.can_manage_community_group(club_id)
 or exists(select 1 from public.community_group_captains c join public.community_group_members m
 on m.group_id=c.group_id and m.user_id=c.user_id
 where c.group_id=arena_club_match_roster.club_id and c.user_id=(select auth.uid())
 and c.starts_at<=now() and (c.ends_at is null or c.ends_at>now())
 and (c.exercise_id is null or c.exercise_id=(select p.exercise_id from public.arena_club_match_proposals p where p.id=arena_club_match_roster.match_id)))
);
create policy arena_club_locks_read on public.arena_club_match_locks for select to authenticated using(
 exists(select 1 from public.arena_club_match_proposals p where p.id=arena_club_match_locks.match_id)
);
create function private.arena_club_can_select(p_club uuid,p_exercise uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (coalesce(private.can_manage_community_group(p_club),false) or exists(
 select 1 from public.community_group_captains c join public.community_group_members m on m.group_id=c.group_id and m.user_id=c.user_id
 where c.group_id=p_club and c.user_id=auth.uid() and c.starts_at<=now() and (c.ends_at is null or c.ends_at>now())
 and (c.exercise_id is null or c.exercise_id=p_exercise)))
$$;
revoke all on function private.arena_club_can_select(uuid,uuid) from public,anon,authenticated;

create function public.arena_set_club_roster(p_match uuid,p_club uuid,p_users uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id) or not private.arena_club_can_select(p_club,v.exercise_id)
 or exists(select 1 from public.arena_club_match_locks l where l.match_id=p_match and l.club_id=p_club)
 or p_users is null or cardinality(p_users)>v.team_size
 or (select count(distinct u) from unnest(p_users) u)<>cardinality(p_users)
 or exists(select 1 from unnest(p_users) u where not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=u))
 or exists(select 1 from public.arena_club_match_roster r where r.match_id=p_match and r.club_id<>p_club and r.user_id=any(p_users))
 then raise exception 'Invalid or locked roster'; end if;
 delete from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club and not(r.user_id=any(p_users));
 insert into public.arena_club_match_roster(match_id,club_id,user_id)
 select p_match,p_club,u from unnest(p_users) u on conflict(match_id,user_id) do nothing;
end $$;

create function public.arena_respond_club_roster(p_match uuid,p_accept boolean)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or auth.uid() is null or p_accept is null or v.status<>'accepted' or now()>=v.starts_at
 then raise exception 'Invitation unavailable'; end if;
 update public.arena_club_match_roster r set response=case when p_accept then 'accepted' else 'declined' end
 where r.match_id=p_match and r.user_id=auth.uid()
 and exists(select 1 from public.community_group_members m where m.group_id=r.club_id and m.user_id=r.user_id)
 and not exists(select 1 from public.arena_club_match_locks l where l.match_id=r.match_id and l.club_id=r.club_id);
 if not found then raise exception 'No editable invitation'; end if;
end $$;

create function public.arena_lock_club_roster(p_match uuid,p_club uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id) or not private.arena_club_can_select(p_club,v.exercise_id)
 or (select count(*) from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club and r.response='accepted'
 and exists(select 1 from public.community_group_members m where m.group_id=r.club_id and m.user_id=r.user_id))<>v.team_size
 then raise exception 'Full consenting team required'; end if;
 insert into public.arena_club_match_locks(match_id,club_id) values(p_match,p_club) on conflict do nothing;
end $$;

revoke all on function public.community_set_captain(uuid,uuid,uuid,timestamptz,timestamptz),
 public.community_remove_captain(uuid),public.arena_propose_club_match_v2(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid),
 public.arena_set_club_roster(uuid,uuid,uuid[]),public.arena_respond_club_roster(uuid,boolean),public.arena_lock_club_roster(uuid,uuid)
 from public,anon,authenticated;
grant execute on function public.community_set_captain(uuid,uuid,uuid,timestamptz,timestamptz),
 public.community_remove_captain(uuid),public.arena_propose_club_match_v2(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid),
 public.arena_set_club_roster(uuid,uuid,uuid[]),public.arena_respond_club_roster(uuid,boolean),public.arena_lock_club_roster(uuid,uuid)
 to authenticated;
