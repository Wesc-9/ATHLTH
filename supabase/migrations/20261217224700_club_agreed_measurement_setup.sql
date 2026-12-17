-- Agree the canonical Arena activity or strength measurement before acceptance.
alter table public.arena_club_match_proposals
 add column arena_template_id uuid references public.athlth_tournament_activity_templates(id) on delete restrict,
 add column arena_template_title text,
 add column arena_template_target numeric,
 add column weight_reps integer check(weight_reps between 1 and 100),
 add column weight_basis text check(weight_basis in ('totalKilograms','kilogramsPerHand','machineStackKilograms')),
 add constraint club_measurement_identity check(arena_template_id is null or exercise_id is null);
alter table public.arena_club_match_proposals drop constraint arena_club_series_fields,
 add constraint arena_club_series_fields check(
 (series_id is null and series_title is null and round_number is null and round_count is null) or
 (series_id is not null and series_title is not null and char_length(btrim(series_title)) between 3 and 80
 and round_count is not null and round_number is not null and round_count between 2 and 8 and round_number between 1 and round_count and format='team'
 and (exercise_id is not null or arena_template_id is not null)));
grant select(arena_template_id,arena_template_title,arena_template_target,weight_reps,weight_basis) on public.arena_club_match_proposals to authenticated;
create function public.arena_propose_club_match_v6(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer,
 p_yellow_cards boolean,p_captain_double boolean,p_absence_percent integer,p_mvp_points integer,
 p_template uuid,p_weight_reps integer,p_weight_basis text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid; a public.athlth_tournament_activity_templates%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_template is not null then
  select * into a from public.athlth_tournament_activity_templates t where t.id=p_template and t.is_active;
  if not found or p_exercise is not null or not coalesce(private.arena_club_metric_matches(p_metric,a.metric),false)
  or a.target_value is null or a.target_value<=0 then raise exception 'Invalid activity template'; end if;
 elsif p_format='team' then
  if p_metric not in ('repetitions','weight') or p_exercise is null or not exists(
   select 1 from public.exercise_catalog e where e.id=p_exercise and e.is_published and not e.competition_hold_only
   and e.category in ('strength','core','strength-endurance','carry','conditioning'))
  then raise exception 'Choose a supported exercise or Arena template'; end if;
 end if;
 if p_metric='weight' and (p_weight_reps is null or p_weight_reps not between 1 and 100 or p_weight_basis is null or p_weight_basis not in ('totalKilograms','kilogramsPerHand','machineStackKilograms'))
 then raise exception 'Invalid weight measurement'; end if;
 v_id:=public.arena_propose_club_match_v5(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 p_aggregation,p_metric,p_team_size,p_exercise,p_registration_deadline,p_lineup_deadline,p_selection_mode,p_short_team_policy,p_minimum_team_size,
 p_yellow_cards,p_captain_double,p_absence_percent,p_mvp_points);
 update public.arena_club_match_proposals set arena_template_id=p_template,arena_template_title=a.title,arena_template_target=a.target_value,
 weight_reps=case when p_metric='weight' then p_weight_reps end,weight_basis=case when p_metric='weight' then p_weight_basis end where id=v_id;
 return v_id;
end $$;
revoke all on function public.arena_propose_club_match_v6(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer,boolean,boolean,integer,integer,uuid,integer,text) from public,anon,authenticated;
grant execute on function public.arena_propose_club_match_v6(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer,boolean,boolean,integer,integer,uuid,integer,text) to authenticated;

create or replace function public.arena_propose_club_series(p_title text,p_rounds jsonb) returns uuid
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
  or ((item->>'p_exercise') is null and (item->>'p_template') is null) or (previous_end is not null and v_start<previous_end)
  then raise exception 'Invalid exercise schedule'; end if;
  fixture:=public.arena_propose_club_match_v6(home,away,item->>'p_title','team',v_start,v_end,
  item->>'p_aggregation',item->>'p_metric',(item->>'p_team_size')::integer,(item->>'p_exercise')::uuid,
  registration,(item->>'p_lineup_deadline')::timestamptz,item->>'p_selection_mode',item->>'p_short_team_policy',
  (item->>'p_minimum_team_size')::integer,(item->>'p_yellow_cards')::boolean,(item->>'p_captain_double')::boolean,
  (item->>'p_absence_percent')::integer,(item->>'p_mvp_points')::integer,(item->>'p_template')::uuid,coalesce((item->>'p_weight_reps')::integer,1),coalesce(item->>'p_weight_basis','totalKilograms'));
  update public.arena_club_match_proposals set series_id=series,series_title=btrim(p_title),round_number=position,round_count=n where id=fixture;
  previous_end:=v_end;
 end loop;
 return series;
end $$;
create function private.arena_club_agreed_measurement_matches(p_match uuid,p_event uuid,p_candidate uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select
  private.arena_club_metric_matches(p.metric,d.metric)
  and (p.exercise_id is null or c.exercise_id=p.exercise_id)
  and (p.arena_template_id is null or (c.activity_template_id=p.arena_template_id and d.title=p.arena_template_title and d.target_value is not distinct from p.arena_template_target))
  and (p.weight_reps is null or (
   rule.value->>'measure'=case when p.weight_reps=1 then 'heaviest' else 'heaviestForReps' end
   and (rule.value->>'repetitions')::integer=p.weight_reps and rule.value->>'loadBasis'=p.weight_basis
   and (rule.value->>'attempts')::integer=1 and rule.value->>'loadMode'='individual'))
  from public.arena_club_match_proposals p
  join public.athlth_tournament_exercise_candidates c on c.id=p_candidate and c.tournament_id=p_event
  join private.athlth_single_event_exercise_definitions(p_event) d on d.candidate_id=c.id
  left join lateral (select private.athlth_shared_manual_strength_rule(p_event,p_candidate) value) rule on true
  where p.id=p_match),false)
$$;
revoke all on function private.arena_club_agreed_measurement_matches(uuid,uuid,uuid) from public,anon,authenticated;

create or replace function public.arena_prepare_club_event(p_match uuid,p_club uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; t public.athlth_tournaments%rowtype;
 actor uuid:=auth.uid(); event_id uuid; d record; invited uuid[]; all_players uuid[]; hours integer; selected_id uuid; activity text; e public.exercise_catalog%rowtype; a public.athlth_tournament_activity_templates%rowtype; rules jsonb;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or v.schedule_state='cancelled' or v.format<>'team'
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not coalesce(private.can_manage_community_group(p_club),false)
 or v.starts_at<=now() or v.registration_deadline is null
 or (select count(*) from public.arena_club_match_locks k where k.match_id=v.id)<>2
 or exists(select 1 from public.arena_club_event_links l where l.match_id=v.id)
 then raise exception 'Both teams must be locked and the exercise unstarted'; end if;
 if v.arena_template_id is not null then
  select * into a from public.athlth_tournament_activity_templates x where x.id=v.arena_template_id and x.is_active;
  if not found or a.title is distinct from v.arena_template_title or a.target_value is distinct from v.arena_template_target
    or not coalesce(private.arena_club_metric_matches(v.metric,a.metric),false) then raise exception 'Arena template changed'; end if;
  selected_id:=a.id; activity:=a.activity_type;
 else
  select * into e from public.exercise_catalog x where x.id=v.exercise_id and x.is_published and not x.competition_hold_only
    and x.category in ('strength','core','strength-endurance','carry','conditioning');
  if not found or (v.metric<>'repetitions' and (v.metric<>'weight' or v.weight_reps is null))
  then raise exception 'Use explicit Arena measurement setup for this exercise'; end if;
  selected_id:=e.id; activity:='strength';
 end if;
 rules:=jsonb_build_object('discipline','workout','recordingDevice','any','exerciseScoringVersion',2,
 'competitionEndsAt',v.ends_at,'countdownSeconds',10);
 if v.metric='weight' then
  rules:=rules||jsonb_build_object('scoringMode','ranking','exerciseWeights',jsonb_build_object(e.id::text,1),
   'measureDrafts',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'activity','strength','libraryID',e.id,
    'libraryName',e.name,'measure',case when v.weight_reps=1 then 'heaviest' else 'heaviestForReps' end,
    'repetitions',v.weight_reps,'attempts',1,'kilograms',60,'durationSeconds',1800,'loadMode','individual',
    'loadBasis',v.weight_basis,'pointsWeight',1)));
 end if;
 select array_agg(r.user_id order by r.club_id,r.slot) into all_players
 from public.arena_club_match_roster r where r.match_id=v.id and r.response='accepted';
 if all_players is null or cardinality(all_players)<4
 or exists(select 1 from unnest(all_players) u where not exists(
   select 1 from private.arena_club_representation a join public.arena_club_match_roster r
   on r.match_id=v.id and r.user_id=a.user_id and r.club_id=a.club_id
   where a.scope_id=coalesce(v.series_id,v.id) and a.user_id=u))
 then raise exception 'Confirmed club representation required'; end if;
 invited:=array(select u from unnest(all_players) u where u<>actor);
 hours:=168; -- existing Arena cadence; the exact agreed end in raceRules is the hard cap
 event_id:=public.athlth_tournament_create_competition(
 v.title,'league',null,null,4,2,invited,array[]::text[],'owner',1,null,null,false,
 array[activity]::text[],'owner',7,hours,'all',array[]::integer[],'opponent',false,false,3,1,
 jsonb_build_object('singleEventMode',true,'startMode','scheduled','startsAt',v.starts_at,
 'invitationDays',greatest(1,least(30,ceil(extract(epoch from(v.starts_at-now()))/86400)::integer)),
 'unansweredPolicy','cancel','invitationPermission','admin','joinApproval','admin','allowFeedPost',false,
 'unlock','interval','unit','day','every',1,'environment','any','selectedExerciseIDs',jsonb_build_array(selected_id),
 'raceRules',rules));
 -- Non-playing organizers are not athletes. Remove only the automatically
 -- created owner entry of this brand-new event, before exposing it.
 if not actor=any(all_players) then
  delete from public.athlth_tournament_entries e where e.tournament_id=event_id and e.user_id=actor;
 end if;
 if exists(select e.user_id from public.athlth_tournament_entries e where e.tournament_id=event_id
  except select unnest(all_players)) or exists(select unnest(all_players)
  except select e.user_id from public.athlth_tournament_entries e where e.tournament_id=event_id)
 then raise exception 'Arena roster does not match club agreement'; end if;
 select * into t from public.athlth_tournaments where id=event_id;
 if (select count(*) from private.athlth_single_event_exercise_definitions(event_id))<>1 then raise exception 'Invalid Arena exercise'; end if;
 select x.* into d from private.athlth_single_event_exercise_definitions(event_id) x;
 if not private.arena_club_agreed_measurement_matches(v.id,event_id,d.candidate_id) then raise exception 'Measurement mismatch'; end if;
 -- Pending link is saved now, so athletes can open the lobby and consent.
 -- Existing opponent approval validates the exact accepted entrants and
 -- readiness is still checked by the scheduled Arena starter.
 insert into public.arena_club_event_links(match_id,tournament_id,candidate_id,event_title,definition,rules,rule_version,proposed_by_club)
 values(v.id,event_id,d.candidate_id,t.title,to_jsonb(d),t.race_rules,t.rule_version,p_club);
 return event_id;
end $$;

create or replace function public.arena_propose_club_event_link(p_match uuid,p_event uuid,p_club uuid)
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
 or (v.registration_deadline is not null and (t.start_mode<>'scheduled' or t.planned_starts_at is distinct from v.starts_at))
 or not private.arena_club_event_roster_matches(v.id,t.id)
 or exists(select 1 from public.arena_club_event_links l where l.match_id=v.id)
 then raise exception 'Use an unstarted shared Arena event with the two exact accepted teams'; end if;
 if (select count(*) from private.athlth_single_event_exercise_definitions(t.id))<>1
 then raise exception 'One exercise per club fixture'; end if;
 select x.* into d from private.athlth_single_event_exercise_definitions(t.id) x;
 if not private.arena_club_agreed_measurement_matches(v.id,t.id,d.candidate_id)
 then raise exception 'Exercise or measurement does not match the agreement'; end if;
 insert into public.arena_club_event_links(match_id,tournament_id,candidate_id,event_title,definition,rules,rule_version,proposed_by_club)
 values(v.id,t.id,d.candidate_id,t.title,to_jsonb(d),t.race_rules,t.rule_version,p_club);
end $$;
