
-- A player represents exactly one club across all exercises in an agreement.
-- Private, immutable assignment is not removed when an availability flag or
-- roster position is removed. Current club membership is still required.
create table private.arena_club_representation (
 scope_id uuid not null,
 user_id uuid not null references auth.users(id) on delete cascade,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 primary key(scope_id,user_id)
);
alter table private.arena_club_representation enable row level security;
revoke all on private.arena_club_representation from public,anon,authenticated;

-- Backfill only unambiguous legacy choices. Conflicting legacy assignments
-- remain sealed and must be corrected before starting an affected round.
with choices as (
 select coalesce(p.series_id,p.id) scope_id,r.user_id,r.club_id
 from public.arena_club_match_roster r join public.arena_club_match_proposals p on p.id=r.match_id
 union
 select coalesce(p.series_id,p.id),a.user_id,a.club_id
 from public.arena_club_match_availability a join public.arena_club_match_proposals p on p.id=a.match_id
)
insert into private.arena_club_representation(scope_id,user_id,club_id)
select scope_id,user_id,(array_agg(club_id))[1] from choices
group by scope_id,user_id having count(distinct club_id)=1;

create function private.arena_club_representation_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; scope uuid; assigned uuid; dual boolean;
begin
 select * into v from public.arena_club_match_proposals where id=new.match_id;
 if not found or new.club_id not in(v.challenger_club_id,v.opponent_club_id)
 then raise exception 'Invalid club representation'; end if;
 scope:=coalesce(v.series_id,v.id);
 -- The persistent unique key serializes simultaneous requests in different rounds.
 select club_id into assigned from private.arena_club_representation
 where scope_id=scope and user_id=new.user_id;
 if assigned is null and TG_TABLE_NAME='arena_club_match_roster' then
  select count(distinct m.group_id)=2 into dual from public.community_group_members m
  where m.user_id=new.user_id and m.group_id in(v.challenger_club_id,v.opponent_club_id);
  if dual then raise exception 'Dual-club member must choose representation through availability first'; end if;
 end if;
 if exists(select 1 from public.arena_club_match_roster r join public.arena_club_match_proposals p on p.id=r.match_id
   where coalesce(p.series_id,p.id)=scope and r.user_id=new.user_id and r.club_id<>new.club_id)
 or exists(select 1 from public.arena_club_match_availability a join public.arena_club_match_proposals p on p.id=a.match_id
   where coalesce(p.series_id,p.id)=scope and a.user_id=new.user_id and a.club_id<>new.club_id)
 then raise exception 'Athlete already represents the other club'; end if;
 insert into private.arena_club_representation(scope_id,user_id,club_id)
 values(scope,new.user_id,new.club_id) on conflict(scope_id,user_id) do nothing;
 select club_id into assigned from private.arena_club_representation where scope_id=scope and user_id=new.user_id;
 if assigned is distinct from new.club_id then raise exception 'Athlete already represents the other club'; end if;
 return new;
end $$;
create trigger arena_club_roster_representation before insert or update of match_id,club_id,user_id
on public.arena_club_match_roster for each row execute function private.arena_club_representation_guard();
create trigger arena_club_availability_representation before insert or update of match_id,club_id,user_id
on public.arena_club_match_availability for each row execute function private.arena_club_representation_guard();

create or replace function private.arena_club_viewer_side(p_match uuid) returns uuid
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; home boolean; away boolean; selected uuid; scope uuid;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null then return null; end if;
 scope:=coalesce(v.series_id,v.id);
 home:=coalesce(private.can_manage_community_group(v.challenger_club_id),false) or exists(select 1 from public.community_group_members m where m.group_id=v.challenger_club_id and m.user_id=auth.uid());
 away:=coalesce(private.can_manage_community_group(v.opponent_club_id),false) or exists(select 1 from public.community_group_members m where m.group_id=v.opponent_club_id and m.user_id=auth.uid());
 select a.club_id into selected from private.arena_club_representation a where a.scope_id=scope and a.user_id=auth.uid();
 if selected is not null then
  if (selected=v.challenger_club_id and home) or (selected=v.opponent_club_id and away) then return selected; end if;
  return null; -- Never switch live access merely by leaving the chosen club.
 end if;
 if home and not away then return v.challenger_club_id; end if;
 if away and not home then return v.opponent_club_id; end if;
 return null;
end $$;

create or replace function public.arena_club_schedule_snapshot(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; assigned uuid;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null or not (
 coalesce(private.can_manage_community_group(v.challenger_club_id),false) or coalesce(private.can_manage_community_group(v.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(v.challenger_club_id,v.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 select club_id into assigned from private.arena_club_representation where scope_id=coalesce(v.series_id,v.id) and user_id=auth.uid();
 return jsonb_build_object('state',v.schedule_state,'reason',v.schedule_reason,'represented_club',assigned);
end $$;

-- Refuse to start any round with ambiguous historical representation.
create function private.arena_club_representation_start_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 if new.status='active' and old.status is distinct from new.status then
  select p.* into v from public.arena_club_event_links l join public.arena_club_match_proposals p on p.id=l.match_id where l.tournament_id=new.id;
  if found and exists(select 1 from public.arena_club_match_roster r
   where r.match_id=v.id and r.response='accepted' and not exists(
    select 1 from private.arena_club_representation a where a.scope_id=coalesce(v.series_id,v.id)
      and a.user_id=r.user_id and a.club_id=r.club_id))
  then raise exception 'Resolve player representation before start'; end if;
 end if;
 return new;
end $$;
create trigger arena_club_representation_start_guard before update on public.athlth_tournaments
for each row execute function private.arena_club_representation_start_guard();
revoke all on function private.arena_club_representation_guard(),private.arena_club_representation_start_guard() from public,anon,authenticated;

-- Limit provisional progress counts to the same side as the spectator RPC.
create or replace function public.arena_club_match_result(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
 a_count integer; b_count integer; a_size integer; b_size integer; a_score numeric; b_score numeric; winner text;
 a_missed integer; b_missed integer; a_yellow integer; b_yellow integer; a_penalty integer; b_penalty integer;
 a_terminal integer; b_terminal integer; own_discipline jsonb;
 viewer_side uuid; a_base numeric; b_base numeric; a_percent integer:=0; b_percent integer:=0;
 a_bonus numeric:=0; b_bonus numeric:=0; own_mvp jsonb:='[]'::jsonb;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null or v.status<>'accepted' or not (
 coalesce(private.can_manage_community_group(v.challenger_club_id),false) or coalesce(private.can_manage_community_group(v.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(v.challenger_club_id,v.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 if v.schedule_state='cancelled' then return jsonb_build_object('state','cancelled'); end if;
 select count(*) filter(where r.club_id=v.challenger_club_id),count(*) filter(where r.club_id=v.opponent_club_id) into a_size,b_size from public.arena_club_match_roster r where r.match_id=v.id and r.response='accepted';
 select * into l from public.arena_club_event_links where match_id=p_match;
 if not found or l.approved_at is null then return jsonb_build_object('state','unlinked'); end if;
 select * into t from public.athlth_tournaments where id=l.tournament_id;
 if not found or t.rule_version<>l.rule_version or t.race_rules is distinct from l.rules
 or not private.arena_club_event_roster_matches(v.id,t.id)
 or (select count(*) from private.athlth_single_event_exercise_definitions(t.id))<>1
 or (select to_jsonb(d) from private.athlth_single_event_exercise_definitions(t.id) d where d.candidate_id=l.candidate_id) is distinct from l.definition
 or (t.started_at is not null and (t.started_at<v.starts_at or t.started_at>v.ends_at))
 or exists(select 1 from private.athlth_shared_event_slots s where s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.deadline_at>v.ends_at)
 then return jsonb_build_object('state','invalid'); end if;
 -- Only sealed Arena terminal states count. An invalid submission is a
 -- stryk, but a yellow card is limited to a missed result without submission.
 with states as (
 select r.club_id,s.state,s.submitted_at,
  (s.state='approved' and s.score is not null and s.submitted_at between v.starts_at and v.ends_at
   and s.score>=0 and s.score<=100000000 and (v.metric<>'time' or s.score>0)) valid,
  exists(select 1 from private.arena_club_started_captains c where c.match_id=v.id and c.club_id=r.club_id and c.user_id=r.user_id) captain
 from public.arena_club_match_roster r left join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted'
 )
 select count(*) filter(where club_id=v.challenger_club_id and valid),
 count(*) filter(where club_id=v.opponent_club_id and valid),
 count(*) filter(where club_id=v.challenger_club_id and (valid or state='missed')),
 count(*) filter(where club_id=v.opponent_club_id and (valid or state='missed')),
 count(*) filter(where club_id=v.challenger_club_id and state='missed'),
 count(*) filter(where club_id=v.opponent_club_id and state='missed'),
 count(*) filter(where club_id=v.challenger_club_id and v.yellow_cards and state='missed' and submitted_at is null),
 count(*) filter(where club_id=v.opponent_club_id and v.yellow_cards and state='missed' and submitted_at is null),
 coalesce(sum(case when captain then 2 else 1 end) filter(where club_id=v.challenger_club_id and v.yellow_cards and state='missed' and submitted_at is null),0),
 coalesce(sum(case when captain then 2 else 1 end) filter(where club_id=v.opponent_club_id and v.yellow_cards and state='missed' and submitted_at is null),0)
 into a_count,b_count,a_terminal,b_terminal,a_missed,b_missed,a_yellow,b_yellow,a_penalty,b_penalty from states;
 if t.status='cancelled' then return jsonb_build_object('state','cancelled'); end if;
 if t.status<>'completed' or a_terminal<>a_size or b_terminal<>b_size then
  return jsonb_build_object('state',case when t.status='completed' then 'incomplete' else 'progress' end,
  'home_count',case when private.arena_club_viewer_side(v.id)=v.challenger_club_id then a_terminal end,
  'away_count',case when private.arena_club_viewer_side(v.id)=v.opponent_club_id then b_terminal end,
  'home_size',case when private.arena_club_viewer_side(v.id)=v.challenger_club_id then a_size end,
  'away_size',case when private.arena_club_viewer_side(v.id)=v.opponent_club_id then b_size end);
 end if;
 with measured as (
 select r.club_id,r.slot,r.user_id,
 case when s.state='approved' and s.submitted_at between v.starts_at and v.ends_at and s.score>=0 and s.score<=100000000
 and (v.metric<>'time' or s.score>0) then s.score end score,
 exists(select 1 from private.arena_club_started_captains c where c.match_id=v.id and c.club_id=r.club_id and c.user_id=r.user_id) captain
 from public.arena_club_match_roster r left join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted'
 ), paired as (
 select x.*,private.arena_club_duel_points(x.score,y.score,v.metric='time',x.captain,v.captain_double) points
 from measured x left join measured y on x.slot=y.slot and x.club_id<>y.club_id
 ), totals as (
 select club_id,case v.aggregation
 when 'points' then sum(points)*case when v.short_team_policy='handicap' then v.team_size::numeric/count(*) else 1 end
 when 'total' then coalesce(sum(score),0)*case when v.short_team_policy='handicap' then v.team_size::numeric/count(*) else 1 end
 when 'average' then case when v.metric='time' then coalesce(avg(score),0) else sum(coalesce(score,0))/count(*) end
 else case when v.metric='time' then coalesce(min(score),0) else coalesce(max(score),0) end end val
 from paired group by club_id)
 select max(val) filter(where club_id=v.challenger_club_id),max(val) filter(where club_id=v.opponent_club_id) into a_score,b_score from totals;
 a_base:=a_score; b_base:=b_score;
 if v.aggregation='points' and v.mvp_points>0 then
  -- One bonus pool per exercise, shared by exact ties in the approved raw metric.
  with eligible as (
   select r.club_id,r.user_id,s.score
   from public.arena_club_match_roster r join private.athlth_shared_event_scores s
   on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
   where r.match_id=v.id and r.response='accepted' and s.state='approved'
   and s.score is not null and s.submitted_at between v.starts_at and v.ends_at
   and s.score>=0 and s.score<=100000000 and (v.metric<>'time' or s.score>0)
  ), ranked as (
   select e.*,rank() over(order by case when v.metric='time' then e.score else -e.score end) place
   from eligible e
  ), awards as (
   select r.*,v.mvp_points::numeric/count(*) over() bonus from ranked r where r.place=1
  )
  select coalesce(sum(bonus) filter(where club_id=v.challenger_club_id),0),
         coalesce(sum(bonus) filter(where club_id=v.opponent_club_id),0),
         coalesce(jsonb_agg(jsonb_build_object('user_id',user_id,'bonus',bonus)) filter(where
           coalesce(private.can_manage_community_group(club_id),false) or exists(
            select 1 from public.community_group_members m where m.group_id=awards.club_id and m.user_id=auth.uid())), '[]'::jsonb)
  into a_bonus,b_bonus,own_mvp from awards;
 end if;
 if v.aggregation<>'points' then
  a_percent:=least(100,a_penalty*v.absence_percent); b_percent:=least(100,b_penalty*v.absence_percent);
  a_score:=private.arena_club_adjust_measurement(a_base,a_percent,v.metric='time');
  b_score:=private.arena_club_adjust_measurement(b_base,b_percent,v.metric='time');
 end if;
 if v.aggregation='points' then
  a_score:=a_score-a_penalty+a_bonus; b_score:=b_score-b_penalty+b_bonus;
  winner:=case when a_score=b_score then 'draw' when a_score>b_score then 'home' else 'away' end;
 elsif v.metric='time' and a_missed<>b_missed then
  -- A missing timed result cannot improve a team's time. Fewer misses
  -- take priority; equal numbers of misses use the measured times.
  winner:=case when a_missed<b_missed then 'home' else 'away' end;
 else
  winner:=case when a_score=b_score then 'draw' when (v.metric='time' and a_score<b_score) or (v.metric<>'time' and a_score>b_score) then 'home' else 'away' end;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('user_id',r.user_id,'penalty',case
  when v.yellow_cards and s.submitted_at is null then case when exists(select 1 from private.arena_club_started_captains c where c.match_id=v.id and c.club_id=r.club_id and c.user_id=r.user_id) then 2 else 1 end
  else 0 end)),'[]'::jsonb) into own_discipline
 from public.arena_club_match_roster r join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted' and s.state='missed'
 and (coalesce(private.can_manage_community_group(r.club_id),false) or exists(select 1 from public.community_group_members m where m.group_id=r.club_id and m.user_id=auth.uid()));
 return jsonb_build_object('state','completed','home_count',a_count,'away_count',b_count,'home_size',a_size,'away_size',b_size,
 'home_score',a_score,'away_score',b_score,'winner',winner,'home_missed',a_missed,'away_missed',b_missed,
 'home_yellow',a_yellow,'away_yellow',b_yellow,'home_penalty',a_penalty,'away_penalty',b_penalty,'own_discipline',own_discipline,
 'home_base',a_base,'away_base',b_base,'home_percent',a_percent,'away_percent',b_percent,
 'home_mvp_bonus',a_bonus,'away_mvp_bonus',b_bonus,'own_mvp',own_mvp);
end $$;

-- Individual points follow the very same slot pairing, captain multiplier,
-- handicap and award pool as the authoritative final club score.
create function public.arena_club_player_statistics_v2(p_club uuid,p_year integer)
returns table(user_id uuid,name text,rounds bigint,approved bigint,missed bigint,captain_rounds bigint,yellow_cards bigint,mvp_bonus numeric,total_points numeric)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or p_club is null or p_year is null or p_year not between 2026 and 2100
 or not (coalesce(private.can_manage_community_group(p_club),false) or exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=auth.uid()))
 then raise exception 'Club membership required'; end if;
 return query with fixtures as materialized (
  select p.*,l.tournament_id,l.candidate_id,public.arena_club_match_result(p.id) result
  from public.arena_club_match_proposals p join public.arena_club_event_links l on l.match_id=p.id and l.approved_at is not null
  join public.athlth_tournaments t on t.id=l.tournament_id and t.status='completed'
  where p.status='accepted' and p_club in(p.challenger_club_id,p.opponent_club_id)
  and p.starts_at>=make_timestamptz(p_year,1,1,0,0,0,'UTC') and p.starts_at<make_timestamptz(p_year+1,1,1,0,0,0,'UTC')
 ), measured as (
  select f.id match_id,r.user_id,r.club_id,r.slot,f.metric,f.aggregation,f.short_team_policy,f.team_size,f.captain_double,
   s.state,coalesce(pr.username,'Utøver')::text player_name,
   case when s.state='approved' and s.submitted_at between f.starts_at and f.ends_at and s.score>=0 and s.score<=100000000
    and (f.metric<>'time' or s.score>0) then s.score end score,
   exists(select 1 from private.arena_club_started_captains cap where cap.match_id=f.id and cap.club_id=r.club_id and cap.user_id=r.user_id) captain,
   f.yellow_cards and s.state='missed' and s.submitted_at is null yellow,
   coalesce((select sum((award->>'bonus')::numeric) from jsonb_array_elements(coalesce(f.result->'own_mvp','[]'::jsonb)) award
    where (award->>'user_id')::uuid=r.user_id),0) bonus,
   count(*) over(partition by f.id,r.club_id) actual_size
  from fixtures f join public.arena_club_match_roster r on r.match_id=f.id and r.response='accepted'
  join private.athlth_shared_event_scores s on s.tournament_id=f.tournament_id and s.candidate_id=f.candidate_id and s.user_id=r.user_id
  left join public.profiles pr on pr.id=r.user_id
  where f.result->>'state'='completed'
 ), individual as (
  select a.*,case when a.aggregation='points' then
    private.arena_club_duel_points(a.score,b.score,a.metric='time',a.captain,a.captain_double)*
    case when a.short_team_policy='handicap' then a.team_size::numeric/a.actual_size else 1 end
    -case when a.yellow then case when a.captain then 2 else 1 end else 0 end+a.bonus
    else 0 end net
  from measured a left join measured b on b.match_id=a.match_id and b.slot=a.slot and b.club_id<>a.club_id
  where a.club_id=p_club
 )
 select a.user_id,a.player_name,count(*),count(*) filter(where a.state='approved'),count(*) filter(where a.state='missed'),
 count(*) filter(where a.captain),count(*) filter(where a.yellow),sum(a.bonus),sum(a.net)
 from individual a group by a.user_id,a.player_name order by sum(a.net) desc,count(*) desc,a.player_name;
end $$;
revoke all on function public.arena_club_player_statistics_v2(uuid,integer) from public,anon,authenticated;
grant execute on function public.arena_club_player_statistics_v2(uuid,integer) to authenticated;
