-- Group independently scheduled exercise fixtures without creating a second
-- workout/result engine. The series is created and accepted atomically.
alter table public.arena_club_match_proposals
 add column series_id uuid,
 add column series_title text,
 add column round_number integer,
 add column round_count integer,
 add constraint arena_club_series_fields check (
  (series_id is null and series_title is null and round_number is null and round_count is null) or
  (series_id is not null and series_title is not null and char_length(btrim(series_title)) between 3 and 80
   and round_count is not null and round_number is not null and round_count between 2 and 8 and round_number between 1 and round_count and format='team' and exercise_id is not null));
create unique index arena_club_series_round_idx on public.arena_club_match_proposals(series_id,round_number) where series_id is not null;
drop index public.arena_club_match_pending_pair_idx;
create unique index arena_club_match_pending_pair_idx on public.arena_club_match_proposals
 (least(challenger_club_id,opponent_club_id),greatest(challenger_club_id,opponent_club_id)) where status='pending' and series_id is null;
grant select(series_id,series_title,round_number,round_count) on public.arena_club_match_proposals to authenticated;

create function public.arena_propose_club_series(p_title text,p_rounds jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare series uuid:=gen_random_uuid(); item jsonb; fixture uuid; n integer; position integer:=0;
 home uuid; away uuid; registration timestamptz; previous_end timestamptz; v_start timestamptz; v_end timestamptz;
begin
 if auth.uid() is null or p_title is null or char_length(btrim(p_title)) not between 3 and 80
 or p_rounds is null or jsonb_typeof(p_rounds)<>'array' then raise exception 'Invalid series'; end if;
 n:=jsonb_array_length(p_rounds);
 if n not between 2 and 8 then raise exception 'Choose two to eight rounds'; end if;
 home:=(p_rounds->0->>'p_challenger')::uuid; away:=(p_rounds->0->>'p_opponent')::uuid;
 registration:=(p_rounds->0->>'p_registration_deadline')::timestamptz;
 if home is null or away is null or home=away or registration is null
 or not coalesce(private.can_manage_community_group(home),false) then raise exception 'Club administrator required'; end if;
 perform pg_advisory_xact_lock(hashtextextended('club-series:'||least(home,away)::text||greatest(home,away)::text,0));
 if exists(select 1 from public.arena_club_match_proposals p where p.status='pending' and
  ((p.challenger_club_id=home and p.opponent_club_id=away) or (p.challenger_club_id=away and p.opponent_club_id=home)))
 then raise exception 'Resolve the existing proposal first'; end if;
 for item in select value from jsonb_array_elements(p_rounds) loop
  position:=position+1;
  v_start:=(item->>'p_starts_at')::timestamptz; v_end:=(item->>'p_ends_at')::timestamptz;
  if (item->>'p_challenger')::uuid is distinct from home or (item->>'p_opponent')::uuid is distinct from away
  or item->>'p_format' is distinct from 'team' or (item->>'p_registration_deadline')::timestamptz is distinct from registration
  or (item->>'p_exercise') is null or (previous_end is not null and v_start<previous_end)
  then raise exception 'Invalid exercise schedule'; end if;
  fixture:=public.arena_propose_club_match_v5(home,away,item->>'p_title','team',v_start,v_end,
  item->>'p_aggregation',item->>'p_metric',(item->>'p_team_size')::integer,(item->>'p_exercise')::uuid,
  registration,(item->>'p_lineup_deadline')::timestamptz,item->>'p_selection_mode',item->>'p_short_team_policy',
  (item->>'p_minimum_team_size')::integer,(item->>'p_yellow_cards')::boolean,(item->>'p_captain_double')::boolean,
  (item->>'p_absence_percent')::integer,(item->>'p_mvp_points')::integer);
  update public.arena_club_match_proposals set series_id=series,series_title=btrim(p_title),round_number=position,round_count=n where id=fixture;
  previous_end:=v_end;
 end loop;
 return series;
end $$;

-- A response to any series round is a response to the complete agreement.
create or replace function public.arena_respond_club_match(p_match uuid,p_decision text)
returns void language plpgsql security definer
set search_path=pg_catalog,public,private as $$
declare v_actor uuid:=auth.uid(); v_row public.arena_club_match_proposals%rowtype;
begin
  if v_actor is null or p_decision is null or p_decision not in ('accepted','declined','cancelled') then
    raise exception 'Invalid decision';
  end if;
  select * into v_row from public.arena_club_match_proposals where id=p_match;
  if not found then raise exception 'Proposal unavailable'; end if;
  if v_row.series_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('club-response:'||v_row.series_id::text,0));
    perform 1 from public.arena_club_match_proposals p where p.series_id=v_row.series_id order by p.round_number for update;
    if (select count(*) from public.arena_club_match_proposals p where p.series_id=v_row.series_id and p.status='pending')<>v_row.round_count
    then raise exception 'Series unavailable'; end if;
  end if;
  select * into v_row from public.arena_club_match_proposals where id=p_match for update;
  if not found or v_row.status<>'pending' then raise exception 'Proposal unavailable'; end if;
  if p_decision='cancelled' then
    if not coalesce(private.can_manage_community_group(v_row.challenger_club_id),false) then
      raise exception 'Challenger administrator required';
    end if;
  else
    if not coalesce(private.can_manage_community_group(v_row.opponent_club_id),false) then
      raise exception 'Opponent administrator required';
    end if;
    if p_decision='accepted' and (v_row.starts_at<=now()
      or not exists(select 1 from public.community_groups where id=v_row.challenger_club_id and visibility='public')
      or not exists(select 1 from public.community_groups where id=v_row.opponent_club_id and visibility='public')) then
      raise exception 'Proposal expired or club unavailable';
    end if;
  end if;
  update public.arena_club_match_proposals set status=p_decision,responded_by=v_actor,responded_at=now()
  where id=p_match or (v_row.series_id is not null and series_id=v_row.series_id);
end $$;


-- Viewer side: a member of both clubs cannot switch sides to inspect the
-- opposing live score; only a rostered dual member has a definite side.
create function private.arena_club_viewer_side(p_match uuid) returns uuid
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; home boolean; away boolean; selected uuid;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null then return null; end if;
 home:=coalesce(private.can_manage_community_group(v.challenger_club_id),false) or exists(select 1 from public.community_group_members m where m.group_id=v.challenger_club_id and m.user_id=auth.uid());
 away:=coalesce(private.can_manage_community_group(v.opponent_club_id),false) or exists(select 1 from public.community_group_members m where m.group_id=v.opponent_club_id and m.user_id=auth.uid());
 if home and away then
  select r.club_id into selected from public.arena_club_match_roster r where r.match_id=p_match and r.user_id=auth.uid() and r.response='accepted';
  return selected;
 elsif home then return v.challenger_club_id;
 elsif away then return v.opponent_club_id;
 end if;
 return null;
end $$;

create function public.arena_club_spectator_snapshot(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype;
 t public.athlth_tournaments%rowtype; side uuid; reveal boolean:=false; payload jsonb; status_text text;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null or v.status<>'accepted' or not (
 coalesce(private.can_manage_community_group(v.challenger_club_id),false) or coalesce(private.can_manage_community_group(v.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(v.challenger_club_id,v.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 side:=private.arena_club_viewer_side(v.id);
 if v.schedule_state='cancelled' then return jsonb_build_object('state','cancelled','revealed',false,'players','[]'::jsonb); end if;
 select * into l from public.arena_club_event_links where match_id=v.id;
 if not found or l.approved_at is null then return jsonb_build_object('state','waiting','revealed',false,'players','[]'::jsonb); end if;
 select * into t from public.athlth_tournaments where id=l.tournament_id;
 if not found or not private.arena_club_event_roster_matches(v.id,t.id) or t.rule_version<>l.rule_version
 or t.race_rules is distinct from l.rules
 or (select to_jsonb(d) from private.athlth_single_event_exercise_definitions(t.id) d where d.candidate_id=l.candidate_id) is distinct from l.definition
 then return jsonb_build_object('state','invalid','revealed',false,'players','[]'::jsonb); end if;
 if t.status='cancelled' then return jsonb_build_object('state','cancelled','revealed',false,'players','[]'::jsonb); end if;
 -- Use the authoritative finalization guard; never publish an incomplete round.
 reveal:=t.status='completed' and public.arena_club_match_result(v.id)->>'state'='completed';
 status_text:=case when reveal then 'completed' when t.status='completed' then 'incomplete' else t.status end;
 select coalesce(jsonb_agg(jsonb_build_object('user_id',r.user_id,'club_id',r.club_id,'slot',r.slot,
  'name',coalesce(p.username,'Utøver'),'state',coalesce(s.state,'pending'),
  'score',case when s.state='approved' or (not reveal and s.state='submitted') then s.score end)
  order by r.club_id,r.slot),'[]'::jsonb)
 into payload
 from public.arena_club_match_roster r
 left join public.profiles p on p.id=r.user_id
 left join private.athlth_shared_event_scores s on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted' and (reveal or r.club_id=side);
 return jsonb_build_object('state',status_text,'revealed',reveal,'players',payload);
end $$;

-- Existing participant endpoint must also seal the opponent in a linked
-- club exercise until all athletes have submitted or reached terminal state.
create function private.arena_club_engine_can_reveal(p_tournament uuid,p_candidate uuid,p_user uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select not exists(select 1 from public.arena_club_event_links l where l.tournament_id=p_tournament)
 or p_user=auth.uid()
 or not exists(select 1 from public.athlth_tournament_entries e
  where e.tournament_id=p_tournament and e.response='accepted' and e.removed_at is null
  and not exists(select 1 from private.athlth_shared_event_scores s where s.tournament_id=p_tournament
   and s.candidate_id=p_candidate and s.user_id=e.user_id and s.state in ('submitted','approved','missed','rejected')))
$$;
revoke all on function private.arena_club_viewer_side(uuid),private.arena_club_engine_can_reveal(uuid,uuid,uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.athlth_shared_event_state(p_tournament uuid)
 RETURNS TABLE(candidate_id uuid, title text, metric text, target_value numeric, activity text, sort_order integer, opens_at timestamp with time zone, deadline_at timestamp with time zone, user_id uuid, progress text, score numeric, evidence_note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament;
 if not found or not t.single_event_mode or t.race_rules->>'exerciseScoringVersion' is distinct from '2'
    or not private.athlth_tournament_can_view(t.id) then raise exception 'Competition not accessible'; end if;
 return query select d.candidate_id,d.title,d.metric,d.target_value,d.activity,d.sort_order,
  s.opens_at,s.deadline_at,e.user_id,case when not private.arena_club_engine_can_reveal(t.id,d.candidate_id,e.user_id) then 'pending' when r.state='approved' and r.auto_approved then 'auto_approved' else coalesce(r.state,'pending') end,
  case when private.arena_club_engine_can_reveal(t.id,d.candidate_id,e.user_id) and visible.ok and (e.user_id=actor or (not exists(select 1 from public.athlth_tournament_entries participant
      where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
        and not exists(select 1 from private.athlth_shared_event_scores finished
          where finished.tournament_id=t.id and finished.candidate_id=d.candidate_id
            and finished.user_id=participant.user_id and finished.state in ('submitted','approved') and finished.score is not null)))) then r.score end,
  case when private.arena_club_engine_can_reveal(t.id,d.candidate_id,e.user_id) and visible.ok and t.status<>'completed' and (e.user_id=actor or (not exists(select 1 from public.athlth_tournament_entries participant
      where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
        and not exists(select 1 from private.athlth_shared_event_scores finished
          where finished.tournament_id=t.id and finished.candidate_id=d.candidate_id
            and finished.user_id=participant.user_id and finished.state in ('submitted','approved') and finished.score is not null)))) then r.evidence_note end
 from private.athlth_single_event_exercise_definitions(t.id) d
 left join private.athlth_shared_event_slots s on s.tournament_id=t.id and s.candidate_id=d.candidate_id
 cross join public.athlth_tournament_entries e
 left join private.athlth_shared_event_scores r on r.tournament_id=t.id and r.candidate_id=d.candidate_id and r.user_id=e.user_id
 cross join lateral (select (e.user_id=actor or t.status='completed' and r.state='approved'
   or (t.race_rules->>'duelMode' is distinct from 'true' and t.owner_id=actor)
   or (t.race_rules->>'duelMode'='true' and exists(select 1 from private.athlth_shared_event_scores own
      where own.tournament_id=t.id and own.candidate_id=d.candidate_id and own.user_id=actor and own.state in ('submitted','approved','missed')))) ok) visible
 where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null order by d.sort_order,e.seed;
end;$function$;


-- Season player statistics use only verified, completed rounds. No HealthKit
-- or personal workout history and no incomplete/opposing-side measurements.
create function public.arena_club_player_statistics(p_club uuid,p_year integer)
returns table(user_id uuid,name text,rounds bigint,approved bigint,missed bigint,captain_rounds bigint,yellow_cards bigint,mvp_bonus numeric)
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
 ), athletes as (
  select r.user_id,coalesce(pr.username,'Utøver')::text player_name,s.state,
   exists(select 1 from private.arena_club_started_captains c where c.match_id=f.id and c.club_id=r.club_id and c.user_id=r.user_id) captain,
   f.yellow_cards and s.state='missed' and s.submitted_at is null yellow,
   coalesce((select sum((award->>'bonus')::numeric) from jsonb_array_elements(coalesce(f.result->'own_mvp','[]'::jsonb)) award
    where (award->>'user_id')::uuid=r.user_id),0) bonus
  from fixtures f join public.arena_club_match_roster r on r.match_id=f.id and r.club_id=p_club and r.response='accepted'
  join private.athlth_shared_event_scores s on s.tournament_id=f.tournament_id and s.candidate_id=f.candidate_id and s.user_id=r.user_id
  left join public.profiles pr on pr.id=r.user_id
  where f.result->>'state'='completed'
 )
 select a.user_id,a.player_name,count(*),count(*) filter(where a.state='approved'),count(*) filter(where a.state='missed'),
 count(*) filter(where a.captain),count(*) filter(where a.yellow),sum(a.bonus)
 from athletes a group by a.user_id,a.player_name order by count(*) desc,sum(a.bonus) desc,a.player_name;
end $$;
revoke all on function public.arena_propose_club_series(text,jsonb),public.arena_club_spectator_snapshot(uuid),
 public.arena_club_player_statistics(uuid,integer) from public,anon,authenticated;
grant execute on function public.arena_propose_club_series(text,jsonb),public.arena_club_spectator_snapshot(uuid),
 public.arena_club_player_statistics(uuid,integer) to authenticated;

-- Cross-round comparison is unitless. Do not sum seconds with kilograms.
-- Only verified final rounds contribute; a cancelled/incomplete round does
-- not silently award the other club points.
create function public.arena_club_series_summary(p_series uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare first_round public.arena_club_match_proposals%rowtype; fixture public.arena_club_match_proposals%rowtype;
 result jsonb; items jsonb:='[]'::jsonb; home numeric:=0; away numeric:=0; completed integer:=0; n integer:=0; cancelled integer:=0;
begin
 select * into first_round from public.arena_club_match_proposals p where p.series_id=p_series order by p.round_number limit 1;
 if not found or auth.uid() is null or first_round.status<>'accepted' or not (
 coalesce(private.can_manage_community_group(first_round.challenger_club_id),false) or coalesce(private.can_manage_community_group(first_round.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(first_round.challenger_club_id,first_round.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 for fixture in select * from public.arena_club_match_proposals p where p.series_id=p_series order by p.round_number loop
  n:=n+1;
  result:=public.arena_club_match_result(fixture.id);
  if result->>'state'='completed' then
   completed:=completed+1;
   home:=home+case result->>'winner' when 'home' then 1 when 'draw' then 0.5 else 0 end;
   away:=away+case result->>'winner' when 'away' then 1 when 'draw' then 0.5 else 0 end;
  elsif result->>'state'='cancelled' then cancelled:=cancelled+1; end if;
  items:=items||jsonb_build_array(jsonb_build_object('id',fixture.id,'state',result->>'state','winner',case when result->>'state'='completed' then result->>'winner' end,
   'home_score',case when result->>'state'='completed' then result->'home_score' end,
   'away_score',case when result->>'state'='completed' then result->'away_score' end));
 end loop;
 return jsonb_build_object('home',home,'away',away,'completed',completed,'total',first_round.round_count,
  'cancelled',cancelled,'final',completed=first_round.round_count and n=first_round.round_count,'rounds',items);
end $$;
revoke all on function public.arena_club_series_summary(uuid) from public,anon,authenticated;
grant execute on function public.arena_club_series_summary(uuid) to authenticated;
