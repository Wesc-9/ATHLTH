-- Agreed percentage adjustments and best-player bonus. Never alter source measurements.
alter table public.arena_club_match_proposals
 drop constraint arena_club_points_options,
 add column absence_percent integer not null default 0 check(absence_percent between 0 and 25),
 add column mvp_points integer not null default 0 check(mvp_points between 0 and 3),
 add constraint arena_club_points_options check(
 (aggregation='points' and absence_percent=0) or
 (aggregation<>'points' and not captain_double and mvp_points=0 and yellow_cards=(absence_percent>0)));
grant select(absence_percent,mvp_points) on public.arena_club_match_proposals to authenticated;

create function public.arena_propose_club_match_v5(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer,
 p_yellow_cards boolean,p_captain_double boolean,p_absence_percent integer,p_mvp_points integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if p_absence_percent is null or p_absence_percent not between 0 and 25 or p_mvp_points is null or p_mvp_points not between 0 and 3
 or p_aggregation is null or (p_aggregation='points' and p_absence_percent<>0)
 or (p_aggregation<>'points' and p_mvp_points<>0) then raise exception 'Invalid adjustment rules'; end if;
 v_id:=public.arena_propose_club_match_v4(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 p_aggregation,p_metric,p_team_size,p_exercise,p_registration_deadline,p_lineup_deadline,p_selection_mode,
 p_short_team_policy,p_minimum_team_size,p_yellow_cards,p_captain_double);
 update public.arena_club_match_proposals set absence_percent=p_absence_percent,mvp_points=p_mvp_points,
 yellow_cards=case when p_aggregation='points' then p_yellow_cards else p_absence_percent>0 end where id=v_id;
 return v_id;
end $$;
revoke all on function public.arena_propose_club_match_v5(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer,boolean,boolean,integer,integer) from public,anon,authenticated;
grant execute on function public.arena_propose_club_match_v5(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer,boolean,boolean,integer,integer) to authenticated;

create function private.arena_club_adjust_measurement(p_value numeric,p_percent integer,p_time boolean)
returns numeric language sql immutable set search_path='' as $$
 select p_value*(1+case when p_time then 1 else -1 end*least(100,greatest(0,p_percent))::numeric/100)
$$;
revoke all on function private.arena_club_adjust_measurement(numeric,integer,boolean) from public,anon,authenticated;

create or replace function public.arena_club_match_result(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
 a_count integer; b_count integer; a_size integer; b_size integer; a_score numeric; b_score numeric; winner text;
 a_missed integer; b_missed integer; a_yellow integer; b_yellow integer; a_penalty integer; b_penalty integer;
 a_terminal integer; b_terminal integer; own_discipline jsonb;
 a_base numeric; b_base numeric; a_percent integer:=0; b_percent integer:=0;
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
