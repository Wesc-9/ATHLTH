-- Club Arena: reserve candidates, reusable lineups and an agreement-gated
-- bridge to the existing single-event competition engine. No score submission.
create table public.arena_club_reserve_candidates (
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 primary key(match_id,club_id,user_id)
);
alter table public.arena_club_reserve_candidates enable row level security;
revoke all on public.arena_club_reserve_candidates from public,anon,authenticated;
grant select on public.arena_club_reserve_candidates to authenticated;
create policy club_reserves_read on public.arena_club_reserve_candidates for select to authenticated
 using (private.can_manage_community_group(club_id) or exists (
  select 1 from public.community_group_captains c join public.community_group_members m
   on m.group_id=c.group_id and m.user_id=c.user_id
  where c.group_id=arena_club_reserve_candidates.club_id and c.user_id=(select auth.uid())
    and c.starts_at<=now() and (c.ends_at is null or c.ends_at>now())
    and (c.exercise_id is null or c.exercise_id=(select p.exercise_id from public.arena_club_match_proposals p where p.id=arena_club_reserve_candidates.match_id))
 ));
-- Candidates are private planning notes, not invitations or enrolled athletes.
create function public.arena_set_club_reserves(p_match uuid,p_club uuid,p_users uuid[])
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
 then raise exception 'Invalid reserve list'; end if;
 delete from public.arena_club_reserve_candidates r where r.match_id=p_match and r.club_id=p_club;
 insert into public.arena_club_reserve_candidates(match_id,club_id,user_id)
 select p_match,p_club,u from unnest(p_users) u;
end $$;

create function public.arena_previous_club_lineup(p_match uuid,p_club uuid)
returns table(user_id uuid,slot integer)
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; previous uuid;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or v.status<>'accepted' or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id) then raise exception 'Not authorized'; end if;
 select p.id into previous from public.arena_club_match_proposals p
 join public.arena_club_match_locks l on l.match_id=p.id and l.club_id=p_club
 where p.id<>p_match and p.status='accepted' and p.starts_at<v.starts_at
 and p.exercise_id is not distinct from v.exercise_id and p.metric=v.metric
 order by p.starts_at desc limit 1;
 return query select r.user_id,r.slot from public.arena_club_match_roster r
 where r.match_id=previous and r.club_id=p_club and r.response='accepted'
 and exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=r.user_id)
 and not exists(select 1 from public.arena_club_match_roster o where o.match_id=p_match and o.club_id<>p_club and o.user_id=r.user_id)
 order by r.slot limit v.team_size;
end $$;
create table public.arena_club_event_links (
 match_id uuid primary key references public.arena_club_match_proposals(id) on delete cascade,
 tournament_id uuid not null unique references public.athlth_tournaments(id) on delete cascade,
 candidate_id uuid not null,
 event_title text not null,
 definition jsonb not null,
 rules jsonb not null,
 rule_version integer not null,
 proposed_by_club uuid not null references public.community_groups(id),
 approved_at timestamptz
);
alter table public.arena_club_event_links enable row level security;
revoke all on public.arena_club_event_links from public,anon,authenticated;
grant select(match_id,tournament_id,event_title,definition,proposed_by_club,approved_at) on public.arena_club_event_links to authenticated;
create policy club_event_link_read on public.arena_club_event_links for select to authenticated
 using(exists(select 1 from public.arena_club_match_proposals p where p.id=arena_club_event_links.match_id));

-- Require the exact same consenting athletes, no substitutes or outsiders.
create function private.arena_club_event_roster_matches(p_match uuid,p_event uuid)
returns boolean language sql stable set search_path='' as $$
 select
 (select count(*) from public.arena_club_match_locks l where l.match_id=p_match)=2
 and (select count(*) from public.arena_club_match_roster r where r.match_id=p_match and r.response='accepted')=
     (select p.team_size*2 from public.arena_club_match_proposals p where p.id=p_match)
 and not exists(
  select r.user_id from public.arena_club_match_roster r where r.match_id=p_match and r.response='accepted'
  except select e.user_id from public.athlth_tournament_entries e where e.tournament_id=p_event and e.response='accepted' and e.removed_at is null)
 and not exists(
  select e.user_id from public.athlth_tournament_entries e where e.tournament_id=p_event and e.removed_at is null
  except select r.user_id from public.arena_club_match_roster r where r.match_id=p_match and r.response='accepted')
$$;
revoke all on function private.arena_club_event_roster_matches(uuid,uuid) from public,anon,authenticated;

-- Map the engine's metric names to actual measured units, not display labels.
-- 'time' in the existing engine is a hold duration (higher wins), not fastest time.
create function private.arena_club_metric_matches(p_metric text,p_engine text)
returns boolean language sql immutable set search_path='' as $$
 select case p_metric when 'time' then p_engine in ('distance','fastest_time')
 when 'distance' then p_engine='duration' when 'weight' then p_engine='kilograms'
 when 'repetitions' then p_engine='repetitions' else false end
$$;
revoke all on function private.arena_club_metric_matches(text,text) from public,anon,authenticated;

create function public.arena_propose_club_event_link(p_match uuid,p_event uuid,p_club uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; t public.athlth_tournaments%rowtype; d record;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or v.format<>'team' or now()>=v.starts_at
 or auth.uid() is null or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not coalesce(private.can_manage_community_group(p_club),false)
 then raise exception 'Club administrator required'; end if;
 select * into t from public.athlth_tournaments where id=p_event for update;
 if not found or t.owner_id<>auth.uid() or t.status<>'inviting' or not t.single_event_mode
 or t.race_rules->>'exerciseScoringVersion' is distinct from '2'
 or coalesce(t.race_rules->>'duelMode','false')='true'
 or not private.arena_club_event_roster_matches(v.id,t.id)
 or exists(select 1 from public.arena_club_event_links l where l.match_id=v.id)
 then raise exception 'Use an unstarted shared Arena event with the two exact accepted teams'; end if;
 if (select count(*) from private.athlth_single_event_exercise_definitions(t.id))<>1
 then raise exception 'One exercise per club fixture'; end if;
 select x.* into d from private.athlth_single_event_exercise_definitions(t.id) x;
 if not coalesce(private.arena_club_metric_matches(v.metric,d.metric),false)
 or (v.exercise_id is not null and not exists(select 1 from public.athlth_tournament_exercise_candidates c where c.id=d.candidate_id and c.exercise_id=v.exercise_id))
 then raise exception 'Exercise or measurement does not match the agreement'; end if;
 insert into public.arena_club_event_links(match_id,tournament_id,candidate_id,event_title,definition,rules,rule_version,proposed_by_club)
 values(v.id,t.id,d.candidate_id,t.title,to_jsonb(d),t.race_rules,t.rule_version,p_club);
end $$;

create function public.arena_approve_club_event_link(p_match uuid,p_club uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or auth.uid() is null or v.status<>'accepted' or now()>=v.starts_at or p_club is null
 or p_club not in(v.challenger_club_id,v.opponent_club_id) or not coalesce(private.can_manage_community_group(p_club),false)
 then raise exception 'Club administrator required'; end if;
 select * into l from public.arena_club_event_links where match_id=p_match for update;
 if not found or l.proposed_by_club=p_club or l.approved_at is not null then raise exception 'Other club must approve'; end if;
 select * into t from public.athlth_tournaments where id=l.tournament_id for update;
 if not found or t.status<>'inviting' or t.rule_version<>l.rule_version or t.race_rules is distinct from l.rules
 or not private.arena_club_event_roster_matches(v.id,t.id)
 or (select count(*) from private.athlth_single_event_exercise_definitions(t.id))<>1
 or (select to_jsonb(d) from private.athlth_single_event_exercise_definitions(t.id) d where d.candidate_id=l.candidate_id) is distinct from l.definition
 then raise exception 'Competition configuration changed'; end if;
 update public.arena_club_event_links set approved_at=now() where match_id=p_match;
end $$;

-- Report live completion counts only; measurements remain sealed until the
-- existing engine completes and every rostered athlete has an approved score.
create function public.arena_club_match_result(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
 a_count integer; b_count integer; a_score numeric; b_score numeric; winner text;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null or v.status<>'accepted' or not (
 coalesce(private.can_manage_community_group(v.challenger_club_id),false) or coalesce(private.can_manage_community_group(v.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(v.challenger_club_id,v.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 select * into l from public.arena_club_event_links where match_id=p_match;
 if not found or l.approved_at is null then return jsonb_build_object('state','unlinked'); end if;
 select * into t from public.athlth_tournaments where id=l.tournament_id;
 if not found or t.rule_version<>l.rule_version or t.race_rules is distinct from l.rules
 or not private.arena_club_event_roster_matches(v.id,t.id)
 or (select count(*) from private.athlth_single_event_exercise_definitions(t.id))<>1
 or (select to_jsonb(d) from private.athlth_single_event_exercise_definitions(t.id) d where d.candidate_id=l.candidate_id) is distinct from l.definition
 or (t.started_at is not null and (t.started_at<v.starts_at or t.started_at>v.ends_at))
 or (t.completed_at is not null and t.completed_at>v.ends_at)
 then return jsonb_build_object('state','invalid'); end if;
 select count(*) filter(where r.club_id=v.challenger_club_id), count(*) filter(where r.club_id=v.opponent_club_id)
 into a_count,b_count
 from public.arena_club_match_roster r join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted' and s.state='approved' and s.score is not null
 and s.submitted_at between v.starts_at and v.ends_at
 and s.score>=0 and s.score<=100000000 and (v.metric<>'time' or s.score>0);
 if t.status='cancelled' then return jsonb_build_object('state','cancelled'); end if;
 if t.status<>'completed' or a_count<>v.team_size or b_count<>v.team_size then
  return jsonb_build_object('state',case when t.status='completed' then 'incomplete' else 'progress' end,'home_count',a_count,'away_count',b_count);
 end if;
 with results as (
 select r.club_id,s.score from public.arena_club_match_roster r join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted' and s.state='approved'
 ), totals as (
 select club_id,case v.aggregation when 'total' then sum(score) when 'average' then avg(score)
 else case when v.metric='time' then min(score) else max(score) end end val from results group by club_id)
 select max(val) filter(where club_id=v.challenger_club_id),max(val) filter(where club_id=v.opponent_club_id) into a_score,b_score from totals;
 winner:=case when a_score=b_score then 'draw' when (v.metric='time' and a_score<b_score) or (v.metric<>'time' and a_score>b_score) then 'home' else 'away' end;
 return jsonb_build_object('state','completed','home_count',a_count,'away_count',b_count,'home_score',a_score,'away_score',b_score,'winner',winner);
end $$;
revoke all on function public.arena_set_club_reserves(uuid,uuid,uuid[]),public.arena_previous_club_lineup(uuid,uuid),
 public.arena_propose_club_event_link(uuid,uuid,uuid),public.arena_approve_club_event_link(uuid,uuid),public.arena_club_match_result(uuid) from public,anon,authenticated;
grant execute on function public.arena_set_club_reserves(uuid,uuid,uuid[]),public.arena_previous_club_lineup(uuid,uuid),
 public.arena_propose_club_event_link(uuid,uuid,uuid),public.arena_approve_club_event_link(uuid,uuid),public.arena_club_match_result(uuid) to authenticated;
