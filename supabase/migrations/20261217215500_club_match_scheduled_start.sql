-- Scheduled club fixtures: explicit deadlines, opt-in selection and negotiated short-team policy.
alter table public.arena_club_match_proposals
 add column registration_deadline timestamptz,
 add column lineup_deadline timestamptz,
 add column selection_mode text not null default 'manual' check(selection_mode in ('manual','automatic')),
 add column short_team_policy text not null default 'cancel' check(short_team_policy in ('cancel','normal','handicap')),
 add column minimum_team_size integer check(minimum_team_size between 2 and team_size),
 add column schedule_state text not null default 'planning' check(schedule_state in ('planning','registration','selection','ready','waiting','started','cancelled','completed')),
 add column schedule_reason text,
 add constraint club_schedule_dates check(registration_deadline is null or
  (lineup_deadline is not null and registration_deadline<lineup_deadline and lineup_deadline<starts_at));
grant select(registration_deadline,lineup_deadline,selection_mode,short_team_policy,minimum_team_size,schedule_state) on public.arena_club_match_proposals to authenticated;
alter table public.arena_club_match_availability add column auto_consent boolean not null default false;

create function public.arena_propose_club_match_v3(
 p_challenger uuid,p_opponent uuid,p_title text,p_format text,p_starts_at timestamptz,p_ends_at timestamptz,
 p_aggregation text,p_metric text,p_team_size integer,p_exercise uuid,p_registration_deadline timestamptz,
 p_lineup_deadline timestamptz,p_selection_mode text,p_short_team_policy text,p_minimum_team_size integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if p_registration_deadline is null or p_registration_deadline<=now() or p_lineup_deadline is null
 or p_registration_deadline>=p_lineup_deadline or p_lineup_deadline>=p_starts_at
 or p_selection_mode is null or p_selection_mode not in ('manual','automatic')
 or p_short_team_policy is null or p_short_team_policy not in ('cancel','normal','handicap')
 or p_minimum_team_size is null or p_minimum_team_size not between 2 and p_team_size
 or (p_short_team_policy='cancel' and p_minimum_team_size<>p_team_size)
 then raise exception 'Invalid match schedule'; end if;
 v_id:=public.arena_propose_club_match_v2(p_challenger,p_opponent,p_title,p_format,p_starts_at,p_ends_at,
 p_aggregation,p_metric,p_team_size,p_exercise);
 -- League/cup remain proposal-only; only single team fixtures use the start worker.
 update public.arena_club_match_proposals set registration_deadline=p_registration_deadline,lineup_deadline=p_lineup_deadline,
 selection_mode=p_selection_mode,short_team_policy=p_short_team_policy,minimum_team_size=p_minimum_team_size,
 schedule_state=case when p_format='team' then 'registration' else 'planning' end where id=v_id;
 return v_id;
end $$;

create function private.arena_club_schedule_guard() returns trigger language plpgsql set search_path='' as $$
begin
 if old.registration_deadline is not null and old.status='pending' and new.status='accepted' and now()>=old.registration_deadline
 then raise exception 'Registration has closed'; end if;
 return new;
end $$;
create trigger arena_club_schedule_guard before update on public.arena_club_match_proposals
 for each row execute function private.arena_club_schedule_guard();

create function public.arena_set_club_availability_v2(p_match uuid,p_club uuid,p_available boolean,p_auto_consent boolean)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.schedule_state='cancelled' or now()>=coalesce(v.registration_deadline,v.starts_at)
 or p_auto_consent is null or (p_available and v.selection_mode='automatic' and not p_auto_consent)
 then raise exception 'Registration closed or automatic consent required'; end if;
 perform public.arena_set_club_availability(p_match,p_club,p_available);
 if p_available then update public.arena_club_match_availability set auto_consent=p_auto_consent and v.selection_mode='automatic'
 where match_id=p_match and club_id=p_club and user_id=auth.uid(); end if;
end $$;

-- Older client RPCs are also subject to the negotiated deadlines.
create function private.arena_club_edit_deadline_guard() returns trigger language plpgsql set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; match_uuid uuid;
begin
 match_uuid:=case when TG_OP='DELETE' then old.match_id else new.match_id end;
 select * into v from public.arena_club_match_proposals where id=match_uuid;
 if auth.uid() is not null and found and (v.schedule_state='cancelled' or
 now()>=case when TG_TABLE_NAME='arena_club_match_availability' then coalesce(v.registration_deadline,v.starts_at)
 else coalesce(v.lineup_deadline,v.starts_at) end)
 then raise exception 'Club deadline passed'; end if;
 if TG_OP='DELETE' then return old; else return new; end if;
end $$;
create trigger arena_club_availability_deadline before insert or update or delete on public.arena_club_match_availability
 for each row execute function private.arena_club_edit_deadline_guard();
create trigger arena_club_roster_deadline before insert or update or delete on public.arena_club_match_roster
 for each row execute function private.arena_club_edit_deadline_guard();
create trigger arena_club_reserve_deadline before insert or update or delete on public.arena_club_reserve_candidates
 for each row execute function private.arena_club_edit_deadline_guard();
create trigger arena_club_lock_deadline before insert or update or delete on public.arena_club_match_locks
 for each row execute function private.arena_club_edit_deadline_guard();

create or replace function public.arena_lock_club_roster(p_match uuid,p_club uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; n integer;
begin
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or v.schedule_state='cancelled' or now()>=coalesce(v.lineup_deadline,v.starts_at)
 or (v.selection_mode='automatic' and now()<v.registration_deadline)
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id) then raise exception 'Cannot lock roster'; end if;
 select count(*) into n from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club and r.response='accepted'
 and exists(select 1 from public.community_group_members m where m.group_id=r.club_id and m.user_id=r.user_id);
 if n<coalesce(v.minimum_team_size,v.team_size) or n>v.team_size or n<>(select count(*) from public.arena_club_match_roster r where r.match_id=p_match and r.club_id=p_club)
 then raise exception 'All selected athletes must consent and minimum team size must be met'; end if;
 insert into public.arena_club_match_locks(match_id,club_id) values(p_match,p_club) on conflict do nothing;
end $$;

create or replace function private.arena_club_event_roster_matches(p_match uuid,p_event uuid)
returns boolean language sql stable set search_path='' as $$
 select coalesce((
 select p.schedule_state<>'cancelled' and
 (select count(*) from public.arena_club_match_locks l where l.match_id=p.id)=2
 and (select count(*) from public.arena_club_match_roster r where r.match_id=p.id and r.club_id=p.challenger_club_id and r.response='accepted') between coalesce(p.minimum_team_size,p.team_size) and p.team_size
 and (select count(*) from public.arena_club_match_roster r where r.match_id=p.id and r.club_id=p.opponent_club_id and r.response='accepted') between coalesce(p.minimum_team_size,p.team_size) and p.team_size
 and not exists(select r.user_id from public.arena_club_match_roster r where r.match_id=p.id and r.response='accepted'
  except select e.user_id from public.athlth_tournament_entries e where e.tournament_id=p_event and e.response='accepted' and e.removed_at is null)
 and not exists(select e.user_id from public.athlth_tournament_entries e where e.tournament_id=p_event and e.removed_at is null
  except select r.user_id from public.arena_club_match_roster r where r.match_id=p.id and r.response='accepted')
 from public.arena_club_match_proposals p where p.id=p_match),false)
$$;

-- All start paths must honor the club agreement, not only the cron worker.
create function private.arena_club_link_start_guard() returns trigger language plpgsql set search_path='' as $$
declare l public.arena_club_event_links%rowtype; v public.arena_club_match_proposals%rowtype;
begin
 if new.status='active' and old.status is distinct from new.status then
  select * into l from public.arena_club_event_links where tournament_id=new.id;
  if found then
   select * into v from public.arena_club_match_proposals where id=l.match_id;
   if l.approved_at is null or v.schedule_state='cancelled' or now()<v.starts_at or now()>=v.ends_at
   or (v.registration_deadline is not null and (new.start_mode<>'scheduled' or new.planned_starts_at is distinct from v.starts_at))
   or new.rule_version<>l.rule_version or new.race_rules is distinct from l.rules
   or not private.arena_club_event_roster_matches(v.id,new.id)
   or (select count(*) from private.athlth_single_event_exercise_definitions(new.id))<>1
   or (select to_jsonb(d) from private.athlth_single_event_exercise_definitions(new.id) d where d.candidate_id=l.candidate_id) is distinct from l.definition
   then raise exception 'Club agreement not ready'; end if;
  end if;
 end if;
 return new;
end $$;
create trigger arena_club_link_start_guard before update on public.athlth_tournaments for each row execute function private.arena_club_link_start_guard();

-- The worker uses the existing Arena starter and never bypasses readiness.
create function private.arena_process_club_schedules() returns void
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; side uuid; l public.arena_club_event_links%rowtype; n integer; short boolean; engine_state text;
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
     delete from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=side and
       (r.response<>'accepted' or not exists(select 1 from public.community_group_members m where m.group_id=side and m.user_id=r.user_id));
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

create function public.arena_club_schedule_snapshot(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 select * into v from public.arena_club_match_proposals where id=p_match;
 if not found or auth.uid() is null or not (
 coalesce(private.can_manage_community_group(v.challenger_club_id),false) or coalesce(private.can_manage_community_group(v.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(v.challenger_club_id,v.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 return jsonb_build_object('state',v.schedule_state,'reason',v.schedule_reason);
end $$;
revoke all on function private.arena_process_club_schedules(),private.arena_club_schedule_guard(),
 private.arena_club_edit_deadline_guard(),private.arena_club_link_start_guard() from public,anon,authenticated;
revoke all on function public.arena_propose_club_match_v3(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer),
 public.arena_set_club_availability_v2(uuid,uuid,boolean,boolean),public.arena_club_schedule_snapshot(uuid) from public,anon,authenticated;
grant execute on function public.arena_propose_club_match_v3(uuid,uuid,text,text,timestamptz,timestamptz,text,text,integer,uuid,timestamptz,timestamptz,text,text,integer),
 public.arena_set_club_availability_v2(uuid,uuid,boolean,boolean),public.arena_club_schedule_snapshot(uuid) to authenticated;
do $$ begin
 if not exists(select 1 from cron.job where jobname='athlth-club-match-schedules') then
  perform cron.schedule('athlth-club-match-schedules','* * * * *','select private.arena_process_club_schedules();');
 end if;
end $$;

create or replace function public.arena_club_match_result(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype; t public.athlth_tournaments%rowtype;
 a_count integer; b_count integer; a_size integer; b_size integer; a_score numeric; b_score numeric; winner text;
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
 if t.status<>'completed' or a_count<>a_size or b_count<>b_size then
  return jsonb_build_object('state',case when t.status='completed' then 'incomplete' else 'progress' end,'home_count',a_count,'away_count',b_count,'home_size',a_size,'away_size',b_size);
 end if;
 with results as (
 select r.club_id,s.score from public.arena_club_match_roster r join private.athlth_shared_event_scores s
 on s.tournament_id=t.id and s.candidate_id=l.candidate_id and s.user_id=r.user_id
 where r.match_id=v.id and r.response='accepted' and s.state='approved'
 ), totals as (
 select club_id,case v.aggregation when 'total' then case when v.short_team_policy='handicap' then sum(score)*v.team_size/count(*) else sum(score) end when 'average' then avg(score)
 else case when v.metric='time' then min(score) else max(score) end end val from results group by club_id)
 select max(val) filter(where club_id=v.challenger_club_id),max(val) filter(where club_id=v.opponent_club_id) into a_score,b_score from totals;
 winner:=case when a_score=b_score then 'draw' when (v.metric='time' and a_score<b_score) or (v.metric<>'time' and a_score>b_score) then 'home' else 'away' end;
 return jsonb_build_object('state','completed','home_count',a_count,'away_count',b_count,'home_size',a_size,'away_size',b_size,'home_score',a_score,'away_score',b_score,'winner',winner);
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
 if not coalesce(private.arena_club_metric_matches(v.metric,d.metric),false)
 or (v.exercise_id is not null and not exists(select 1 from public.athlth_tournament_exercise_candidates c where c.id=d.candidate_id and c.exercise_id=v.exercise_id))
 then raise exception 'Exercise or measurement does not match the agreement'; end if;
 insert into public.arena_club_event_links(match_id,tournament_id,candidate_id,event_title,definition,rules,rule_version,proposed_by_club)
 values(v.id,t.id,d.candidate_id,t.title,to_jsonb(d),t.race_rules,t.rule_version,p_club);
end $$;

