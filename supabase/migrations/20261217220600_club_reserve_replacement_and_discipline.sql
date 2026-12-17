-- Reopen a locked lineup only before its agreed deadline and before any
-- linked Arena event exists; never silently change a confirmed opponent's event.
create function public.arena_reopen_club_lineup(p_match uuid,p_club uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or auth.uid() is null or v.status<>'accepted' or v.schedule_state='cancelled'
 or now()>=coalesce(v.lineup_deadline,v.starts_at)
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id)
 or exists(select 1 from public.arena_club_event_links l where l.match_id=p_match)
 then raise exception 'Lineup cannot be reopened'; end if;
 delete from public.arena_club_match_locks l where l.match_id=p_match and l.club_id=p_club;
end $$;
revoke all on function public.arena_reopen_club_lineup(uuid,uuid) from public,anon,authenticated;
grant execute on function public.arena_reopen_club_lineup(uuid,uuid) to authenticated;

create or replace function private.arena_process_club_schedules() returns void
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; side uuid; l public.arena_club_event_links%rowtype; n integer; short boolean; engine_state text; excluded uuid[];
begin
 for v in select * from public.arena_club_match_proposals p
 where p.status='accepted' and p.format='team' and p.registration_deadline is not null
 and p.schedule_state not in ('cancelled','completed') and p.registration_deadline<=now()
 order by p.starts_at limit 100 for update skip locked
 loop
  if v.schedule_state='started' then
   select t.status into engine_state from public.arena_club_event_links e join public.athlth_tournaments t on t.id=e.tournament_id where e.match_id=v.id;
   if engine_state='completed' then update public.arena_club_match_proposals set schedule_state='completed' where id=v.id;
   elsif engine_state='cancelled' then update public.arena_club_match_proposals set schedule_state='cancelled',schedule_reason='arena_not_ready' where id=v.id; end if;
   continue;
  end if;
  if v.schedule_state='registration' then
   if v.selection_mode='automatic' then
    foreach side in array array[v.challenger_club_id,v.opponent_club_id] loop
     if not exists(select 1 from public.arena_club_match_locks k where k.match_id=v.id and k.club_id=side) then
      delete from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=side and r.response='invited';
      insert into public.arena_club_match_roster(match_id,club_id,user_id,slot,response)
      with free as (select i,row_number() over(order by i) rn from generate_series(1,v.team_size) i where not exists(
        select 1 from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=side and r.slot=i)),
      volunteers as (select a.user_id,row_number() over(order by a.created_at,a.user_id) rn
        from public.arena_club_match_availability a where a.match_id=v.id and a.club_id=side and a.auto_consent
        and exists(select 1 from public.community_group_members m where m.group_id=side and m.user_id=a.user_id)
        and not exists(select 1 from public.arena_club_match_roster r where r.match_id=v.id and r.user_id=a.user_id))
      select v.id,side,a.user_id,f.i,'accepted' from free f join volunteers a using(rn)
      on conflict(match_id,user_id) do nothing;
     end if;
    end loop;
   end if;
   update public.arena_club_match_proposals set schedule_state='selection' where id=v.id;
  end if;
  if now()>=v.lineup_deadline then
   short:=false;
   foreach side in array array[v.challenger_club_id,v.opponent_club_id] loop
    if not exists(select 1 from public.arena_club_match_locks k where k.match_id=v.id and k.club_id=side) then
     select coalesce(array_agg(r.user_id),'{}'::uuid[]) into excluded from public.arena_club_match_roster r
       where r.match_id=v.id and r.club_id=side and r.response='declined';
     delete from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=side and
       (r.response<>'accepted' or not exists(select 1 from public.community_group_members m where m.group_id=side and m.user_id=r.user_id));
     if v.selection_mode='automatic' then
      -- Explicitly consenting bench candidates first. No person who
      -- declined or belongs to the opposing roster can be re-enrolled.
      insert into public.arena_club_match_roster(match_id,club_id,user_id,slot,response)
      with free as (
       select i,row_number() over(order by i) rn from generate_series(1,v.team_size) i
       where not exists(select 1 from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=side and r.slot=i)
      ), volunteers as (
       select a.user_id,row_number() over(order by
        exists(select 1 from public.arena_club_reserve_candidates b where b.match_id=v.id and b.club_id=side and b.user_id=a.user_id) desc,
        a.created_at,a.user_id) rn
       from public.arena_club_match_availability a
       where a.match_id=v.id and a.club_id=side and a.auto_consent and not(a.user_id=any(excluded))
       and exists(select 1 from public.community_group_members m where m.group_id=side and m.user_id=a.user_id)
       and not exists(select 1 from public.arena_club_match_roster r where r.match_id=v.id and r.user_id=a.user_id)
      )
      select v.id,side,a.user_id,f.i,'accepted' from free f join volunteers a using(rn)
      on conflict(match_id,user_id) do nothing;
     end if;
    end if;
    select count(*) into n from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=side and r.response='accepted'
      and exists(select 1 from public.community_group_members m where m.group_id=side and m.user_id=r.user_id);
    if n<coalesce(v.minimum_team_size,v.team_size) then short:=true;
    else insert into public.arena_club_match_locks(match_id,club_id) values(v.id,side) on conflict do nothing; end if;
   end loop;
   if short then update public.arena_club_match_proposals set schedule_state='cancelled',schedule_reason='short_team' where id=v.id; continue; end if;
   update public.arena_club_match_proposals set schedule_state='ready' where id=v.id;
  end if;
  if now()>=v.starts_at then
   select * into l from public.arena_club_event_links where match_id=v.id;
   if found and l.approved_at is not null then
    select status into engine_state from public.athlth_tournaments where id=l.tournament_id;
    if engine_state in ('active','completed') then
     update public.arena_club_match_proposals set schedule_state=case when engine_state='completed' then 'completed' else 'started' end where id=v.id;
     continue;
    end if;
    if engine_state='inviting' and now()<v.ends_at then
     begin
      perform private.athlth_competition_start_internal(l.tournament_id);
      update public.arena_club_match_proposals set schedule_state='started' where id=v.id;
      continue;
     exception when others then null;
     end;
    end if;
   end if;
   if now()>=v.starts_at+interval '1 minute' or now()>=v.ends_at then
    update public.arena_club_match_proposals set schedule_state='cancelled',schedule_reason='arena_not_ready' where id=v.id;
   else update public.arena_club_match_proposals set schedule_state='waiting' where id=v.id; end if;
  end if;
 end loop;
end $$;


create or replace function public.arena_club_match_result(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
 a_count integer; b_count integer; a_size integer; b_size integer; a_score numeric; b_score numeric; winner text;
 a_missed integer; b_missed integer; a_yellow integer; b_yellow integer; a_penalty integer; b_penalty integer;
 a_terminal integer; b_terminal integer; own_discipline jsonb;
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
 select coalesce(jsonb_agg(jsonb_build_object('user_id',r.user_id,'penalty',case
  when v.yellow_cards and s.submitted_at is null then case when exists(select 1 from private.arena_club_started_captains c where c.match_id=v.id and c.club_id=r.club_id and c.user_id=r.user_id) then 2 else 1 end
  else 0 end)),'[]'::jsonb) into own_discipline
 from public.arena_club_match_roster r join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted' and s.state='missed'
 and (coalesce(private.can_manage_community_group(r.club_id),false) or exists(select 1 from public.community_group_members m where m.group_id=r.club_id and m.user_id=auth.uid()));
 return jsonb_build_object('state','completed','home_count',a_count,'away_count',b_count,'home_size',a_size,'away_size',b_size,
 'home_score',a_score,'away_score',b_score,'winner',winner,'home_missed',a_missed,'away_missed',b_missed,
 'home_yellow',a_yellow,'away_yellow',b_yellow,'home_penalty',a_penalty,'away_penalty',b_penalty,'own_discipline',own_discipline);
end $$;
