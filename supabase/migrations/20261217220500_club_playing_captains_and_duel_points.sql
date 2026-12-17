-- Distinguish the existing scoped sideline coach (legacy storage name
-- community_group_captains) from the playing captain of a particular fixture.
alter table public.arena_club_match_proposals
 drop constraint arena_club_match_proposals_aggregation_check,
 add constraint arena_club_match_proposals_aggregation_check check(aggregation in ('average','total','best','points')),
 add column yellow_cards boolean not null default false,
 add column captain_double boolean not null default false,
 add constraint arena_club_points_options check(aggregation='points' or (not yellow_cards and not captain_double));
grant select(yellow_cards,captain_double) on public.arena_club_match_proposals to authenticated;

create function public.arena_propose_club_match_v4(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer,
 p_yellow_cards boolean,p_captain_double boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if p_aggregation is null or p_aggregation not in ('average','total','best','points')
 or p_yellow_cards is null or p_captain_double is null
 or (p_aggregation<>'points' and (p_yellow_cards or p_captain_double))
 then raise exception 'Invalid points rules'; end if;
 v_id:=public.arena_propose_club_match_v3(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 case when p_aggregation='points' then 'average' else p_aggregation end,p_metric,p_team_size,p_exercise,
 p_registration_deadline,p_lineup_deadline,p_selection_mode,p_short_team_policy,p_minimum_team_size);
 update public.arena_club_match_proposals set aggregation=p_aggregation,yellow_cards=p_yellow_cards,captain_double=p_captain_double where id=v_id;
 return v_id;
end $$;

create table public.arena_club_match_captains (
 match_id uuid not null,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 user_id uuid not null,
 primary key(match_id,club_id),
 foreign key(match_id,user_id) references public.arena_club_match_roster(match_id,user_id) on delete cascade
);
alter table public.arena_club_match_captains enable row level security;
revoke all on public.arena_club_match_captains from public,anon,authenticated;
grant select on public.arena_club_match_captains to authenticated;
create policy club_match_captain_read on public.arena_club_match_captains for select to authenticated using(
 private.can_manage_community_group(club_id) or exists(
 select 1 from public.community_group_members m where m.group_id=arena_club_match_captains.club_id and m.user_id=(select auth.uid()))
);
create function public.arena_set_match_captain(p_match uuid,p_club uuid,p_user uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or auth.uid() is null or v.status<>'accepted' or v.schedule_state='cancelled'
 or now()>=v.starts_at or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id)
 or exists(select 1 from public.arena_club_event_links l join public.athlth_tournaments t on t.id=l.tournament_id where l.match_id=p_match and t.status<>'inviting')
 or not exists(select 1 from public.arena_club_match_roster r join public.community_group_members m
 on m.group_id=r.club_id and m.user_id=r.user_id where r.match_id=p_match and r.club_id=p_club and r.user_id=p_user and r.response='accepted')
 then raise exception 'Choose a confirmed athlete before start'; end if;
 insert into public.arena_club_match_captains(match_id,club_id,user_id) values(p_match,p_club,p_user)
 on conflict(match_id,club_id) do update set user_id=excluded.user_id;
end $$;

-- Capture captain identity at the start, so subsequent membership changes
-- cannot retroactively change scoring. Do not invent a captain if none chosen.
create table private.arena_club_started_captains (
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 club_id uuid not null,
 user_id uuid not null,
 primary key(match_id,club_id)
);
alter table private.arena_club_started_captains enable row level security;
revoke all on private.arena_club_started_captains from public,anon,authenticated;
create function private.arena_club_capture_captains() returns trigger
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 if new.status='active' and old.status is distinct from new.status then
  select p.* into v from public.arena_club_match_proposals p join public.arena_club_event_links l on l.match_id=p.id where l.tournament_id=new.id;
  if found then
   insert into private.arena_club_started_captains(match_id,club_id,user_id)
   select c.match_id,c.club_id,c.user_id from public.arena_club_match_captains c
   join public.arena_club_match_roster r on r.match_id=c.match_id and r.club_id=c.club_id and r.user_id=c.user_id and r.response='accepted'
   where c.match_id=v.id on conflict(match_id,club_id) do nothing;
   if (v.captain_double or v.yellow_cards) and
    (select count(*) from private.arena_club_started_captains c where c.match_id=v.id)<>2
   then raise exception 'Choose one playing captain for each team before start'; end if;
  end if;
 end if;
 return new;
end $$;
create trigger arena_club_capture_captains before update on public.athlth_tournaments
for each row execute function private.arena_club_capture_captains();

-- Pure paired-slot points. An absent athlete has no measurement, not a
-- fabricated time of zero. Penalties are points, never seconds/kg/metres.
create function private.arena_club_duel_points(p_own numeric,p_other numeric,p_time boolean,p_captain boolean,p_double boolean)
returns numeric language sql immutable set search_path='' as $$
 select (case when p_own is null then 0 when p_other is null then 1 when p_own=p_other then 0.5
 when (p_time and p_own<p_other) or (not p_time and p_own>p_other) then 1 else 0 end)
 * case when p_captain and p_double then 2 else 1 end
$$;
revoke all on function private.arena_club_capture_captains(),private.arena_club_duel_points(numeric,numeric,boolean,boolean,boolean)
from public,anon,authenticated;
revoke all on function public.arena_propose_club_match_v4(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer,boolean,boolean),
 public.arena_set_match_captain(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.arena_propose_club_match_v4(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer,boolean,boolean),
 public.arena_set_match_captain(uuid,uuid,uuid) to authenticated;

create or replace function public.arena_club_match_result(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
 a_count integer; b_count integer; a_size integer; b_size integer; a_score numeric; b_score numeric; winner text;
 a_missed integer; b_missed integer; a_yellow integer; b_yellow integer; a_penalty integer; b_penalty integer;
 a_terminal integer; b_terminal integer;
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
  'home_count',a_terminal,'away_count',b_terminal,'home_size',a_size,'away_size',b_size);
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
 if v.aggregation='points' then
  a_score:=a_score-a_penalty; b_score:=b_score-b_penalty;
  winner:=case when a_score=b_score then 'draw' when a_score>b_score then 'home' else 'away' end;
 elsif v.metric='time' and a_missed<>b_missed then
  -- A missing timed result cannot improve a team's time. Fewer misses
  -- take priority; equal numbers of misses use the measured times.
  winner:=case when a_missed<b_missed then 'home' else 'away' end;
 else
  winner:=case when a_score=b_score then 'draw' when (v.metric='time' and a_score<b_score) or (v.metric<>'time' and a_score>b_score) then 'home' else 'away' end;
 end if;
 return jsonb_build_object('state','completed','home_count',a_count,'away_count',b_count,'home_size',a_size,'away_size',b_size,
 'home_score',a_score,'away_score',b_score,'winner',winner,'home_missed',a_missed,'away_missed',b_missed,
 'home_yellow',a_yellow,'away_yellow',b_yellow,'home_penalty',a_penalty,'away_penalty',b_penalty);
end $$;
