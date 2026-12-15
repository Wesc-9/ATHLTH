-- PENDING, NOT A DEPLOYED MIGRATION. Generate a migration with Supabase CLI
-- and exercise the entire test matrix on a disposable database first.
create table private.athlth_manual_distance_reports (
 tournament_id uuid not null, candidate_id uuid not null, user_id uuid not null,
 meters numeric not null check(meters>0 and meters<=500000), indoor boolean not null,
 photo bytea check(photo is null or octet_length(photo)<=120000),
 required_reviewers uuid[] not null check(cardinality(required_reviewers) between 1 and 128),
 approved_reviewers uuid[] not null default array[]::uuid[], expires_at timestamptz not null,
 primary key(tournament_id,candidate_id,user_id),
 foreign key(tournament_id,candidate_id,user_id) references
 private.athlth_shared_event_scores(tournament_id,candidate_id,user_id) on delete cascade,
 check(not user_id=any(required_reviewers)), check(approved_reviewers <@ required_reviewers)
);
alter table private.athlth_manual_distance_reports enable row level security;
revoke all on private.athlth_manual_distance_reports from public,anon,authenticated;

create or replace function private.athlth_manual_distance_released(p_tournament uuid,p_candidate uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select not exists(select 1 from public.athlth_tournament_entries e
 where e.tournament_id=p_tournament and e.response='accepted' and e.removed_at is null
 and not exists(select 1 from private.athlth_shared_event_scores r
 where r.tournament_id=e.tournament_id and r.candidate_id=p_candidate and r.user_id=e.user_id
 and r.state in ('submitted','approved','missed')));
$$;
revoke all on function private.athlth_manual_distance_released(uuid,uuid) from public,anon,authenticated;

create or replace function public.athlth_shared_manual_distance_submit(
 p_tournament uuid,p_candidate uuid,p_meters numeric,p_indoor boolean,p_evidence text,p_photo_base64 text)
returns void language plpgsql security definer set search_path='' as $$
declare t public.athlth_tournaments%rowtype; d record; actor uuid:=auth.uid(); reviewers uuid[];
 image_bytes bytea; expiry timestamptz;
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' or not t.single_event_mode or
    t.race_rules->>'exerciseScoringVersion' is distinct from '2' or t.proof_mode<>'opponent'
 then raise exception 'Manual distance review unavailable'; end if;
 select * into d from private.athlth_single_event_exercise_definitions(t.id) where candidate_id=p_candidate;
 if not found or d.activity not in ('running','walking') or d.metric<>'duration'
    or d.target_value is null or d.target_value not between 1 and 86400
    or p_meters is null or p_meters not between 0.01 and least(500000,d.target_value*60/3.6)
    or p_indoor is null or (t.required_environment='outdoor' and p_indoor)
    or (t.required_environment in ('indoor','treadmill') and not p_indoor)
    or length(btrim(coalesce(p_evidence,''))) not between 3 and 440
 then raise exception 'Invalid manually reported distance'; end if;
 if p_photo_base64 is not null then
   if length(p_photo_base64)>160000 or length(p_photo_base64)<8
      or p_photo_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' then raise exception 'Invalid photo'; end if;
   image_bytes:=decode(p_photo_base64,'base64');
   if octet_length(image_bytes) not between 4 and 120000
      or substring(image_bytes from 1 for 3)<>decode('ffd8ff','hex')
      or substring(image_bytes from octet_length(image_bytes)-1 for 2)<>decode('ffd9','hex')
   then raise exception 'Invalid JPEG'; end if;
   -- Fail closed until an approved server-side image moderation and decoding
   -- service is integrated. Client JPEG checks alone do not moderate content.
   raise exception 'Photo evidence requires server moderation before activation';
 end if;
 select array_agg(e.user_id order by e.user_id) into reviewers from public.athlth_tournament_entries e
 where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null and e.user_id<>actor;
 if coalesce(cardinality(reviewers),0) not between 1 and 128 then raise exception 'No eligible reviewers'; end if;
 -- Existing canonical submit verifies actor, agreed rule, deadline, candidate
 -- and duplicate state. Both rows are committed together.
 perform private.athlth_shared_event_submit_impl(t.id,p_candidate,p_meters,
   'Manuell distanse · '||case when p_indoor then 'innendørs · ' else 'utendørs · ' end||btrim(p_evidence),null,null);
 expiry:=greatest(clock_timestamp(),(select s.deadline_at from private.athlth_shared_event_slots s
 where s.tournament_id=t.id and s.candidate_id=p_candidate))
 +make_interval(hours=>coalesce((t.race_rules->>'reviewHours')::integer,48));
 insert into private.athlth_manual_distance_reports values(t.id,p_candidate,actor,p_meters,p_indoor,image_bytes,reviewers,array[]::uuid[],expiry)
 on conflict(tournament_id,candidate_id,user_id) do update set meters=excluded.meters,indoor=excluded.indoor,
 photo=excluded.photo,required_reviewers=excluded.required_reviewers,approved_reviewers=array[]::uuid[],expires_at=excluded.expires_at;
end;$$;
revoke all on function public.athlth_shared_manual_distance_submit(uuid,uuid,numeric,boolean,text,text) from public,anon,authenticated;
grant execute on function public.athlth_shared_manual_distance_submit(uuid,uuid,numeric,boolean,text,text) to authenticated;

create or replace function public.athlth_shared_event_submit(p_tournament uuid,p_candidate uuid,p_score numeric,p_evidence text,p_source_workout uuid default null)
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 perform 1 from public.athlth_tournaments t where t.id=p_tournament for update;
 if p_source_workout is null and exists(select 1 from public.athlth_tournaments t
 cross join lateral private.athlth_single_event_exercise_definitions(t.id) d
 where t.id=p_tournament and t.race_rules->>'manualDistanceReview'='true' and d.candidate_id=p_candidate
 and d.metric='duration' and d.activity in ('running','walking'))
 then raise exception 'Manual distance requires explicit participant review'; end if;
 perform private.athlth_shared_event_submit_impl(p_tournament,p_candidate,p_score,p_evidence,p_source_workout,null);
 delete from private.athlth_manual_distance_reports md
 where md.tournament_id=p_tournament and md.candidate_id=p_candidate and md.user_id=auth.uid();
end;$$;
revoke all on function public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid) from public,anon,authenticated;
grant execute on function public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid) to authenticated;

create or replace function private.athlth_review_manual_distance(p_tournament uuid,p_candidate uuid,p_athlete uuid,p_approve boolean)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); report private.athlth_manual_distance_reports%rowtype;
 t public.athlth_tournaments%rowtype; decided boolean;
begin
 if actor is null or actor=p_athlete or p_approve is null then raise exception 'Not an eligible reviewer'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' then raise exception 'Competition is not active'; end if;
 select * into report from private.athlth_manual_distance_reports
 where tournament_id=t.id and candidate_id=p_candidate and user_id=p_athlete for update;
 if not found or report.expires_at<=clock_timestamp() or not actor=any(report.required_reviewers)
 or actor=any(report.approved_reviewers)
 or not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=t.id and e.user_id=actor
 and e.response='accepted' and e.removed_at is null)
 or not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=t.id and e.user_id=p_athlete
 and e.response='accepted' and e.removed_at is null)
 or not private.athlth_manual_distance_released(t.id,p_candidate)
 or not exists(select 1 from private.athlth_shared_event_scores r where r.tournament_id=t.id
 and r.candidate_id=p_candidate and r.user_id=p_athlete and r.state='submitted' and r.score=report.meters)
 then raise exception 'Not an eligible reviewer or report already decided'; end if;
 if not p_approve then
   update private.athlth_shared_event_scores set state='rejected',auto_approved=false
   where tournament_id=t.id and candidate_id=p_candidate and user_id=p_athlete;
   update private.athlth_manual_distance_reports set photo=null,approved_reviewers=array[]::uuid[]
   where tournament_id=t.id and candidate_id=p_candidate and user_id=p_athlete;
 else
   report.approved_reviewers:=array_append(report.approved_reviewers,actor);
   decided:=report.required_reviewers <@ report.approved_reviewers;
   update private.athlth_manual_distance_reports md set approved_reviewers=report.approved_reviewers,
      photo=case when decided then null else md.photo end
   where md.tournament_id=t.id and md.candidate_id=p_candidate and md.user_id=p_athlete;
   if decided then
     update private.athlth_shared_event_scores set state='approved',auto_approved=false
     where tournament_id=t.id and candidate_id=p_candidate and user_id=p_athlete;
   end if;
 end if;
 perform private.athlth_shared_event_tick(t.id);
end;$$;
revoke all on function private.athlth_review_manual_distance(uuid,uuid,uuid,boolean) from public,anon,authenticated;

create or replace function public.athlth_shared_manual_distance_list(p_tournament uuid)
returns table(candidate_id uuid,athlete_id uuid,meters double precision,indoor boolean,has_photo boolean,
 approved_count integer,required_count integer,can_review boolean)
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=p_tournament
 and e.user_id=actor and e.response='accepted' and e.removed_at is null) then raise exception 'Competition not accessible'; end if;
 return query select md.candidate_id,md.user_id,md.meters::double precision,md.indoor,
 md.photo is not null and r.state='submitted' and md.expires_at>clock_timestamp(),
 cardinality(md.approved_reviewers),cardinality(md.required_reviewers),
 actor<>md.user_id and actor=any(md.required_reviewers) and not actor=any(md.approved_reviewers)
 and r.state='submitted' and md.expires_at>clock_timestamp() and t.status='active'
 from private.athlth_manual_distance_reports md join private.athlth_shared_event_scores r
 on (r.tournament_id,r.candidate_id,r.user_id)=(md.tournament_id,md.candidate_id,md.user_id)
 join public.athlth_tournaments t on t.id=md.tournament_id
 join public.athlth_tournament_entries e on e.tournament_id=md.tournament_id and e.user_id=md.user_id
 where md.tournament_id=p_tournament and t.status='active' and r.state in ('submitted','approved','rejected')
 and e.response='accepted' and e.removed_at is null
 and (md.user_id=actor or (actor=any(md.required_reviewers) and private.athlth_manual_distance_released(md.tournament_id,md.candidate_id)));
end;$$;
revoke all on function public.athlth_shared_manual_distance_list(uuid) from public,anon,authenticated;
grant execute on function public.athlth_shared_manual_distance_list(uuid) to authenticated;

create or replace function public.athlth_shared_manual_distance_photo(p_tournament uuid,p_candidate uuid,p_athlete uuid)
returns text language plpgsql stable security definer set search_path='' as $$
declare result text;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not exists(select 1 from public.athlth_shared_manual_distance_list(p_tournament) x
 where x.candidate_id=p_candidate and x.athlete_id=p_athlete and x.has_photo) then raise exception 'Photo not accessible'; end if;
 select replace(encode(md.photo,'base64'),E'\n','') into result from private.athlth_manual_distance_reports md
 where md.tournament_id=p_tournament and md.candidate_id=p_candidate and md.user_id=p_athlete;
 return result;
end;$$;
revoke all on function public.athlth_shared_manual_distance_photo(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.athlth_shared_manual_distance_photo(uuid,uuid,uuid) to authenticated;

CREATE OR REPLACE FUNCTION private.athlth_shared_event_tick(p_tournament uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; slot record; current_time_at timestamptz:=clock_timestamp(); cap timestamptz; athlete_count integer;
begin
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' or not t.single_event_mode or t.race_rules->>'exerciseScoringVersion' is distinct from '2' then return; end if;
 cap:=nullif(t.race_rules->>'competitionEndsAt','')::timestamptz;
 for slot in select s.* from private.athlth_shared_event_slots s where s.tournament_id=t.id and s.closed_at is null order by s.sort_order loop
   if slot.opens_at is null and (cap<=current_time_at or not exists(
      select 1 from private.athlth_shared_event_slots prior where prior.tournament_id=t.id and prior.sort_order<slot.sort_order and prior.closed_at is null)) then
     slot.opens_at:=current_time_at;
     slot.deadline_at:=least(cap,current_time_at+make_interval(hours=>t.completion_hours));
     update private.athlth_shared_event_slots s set opens_at=slot.opens_at,deadline_at=slot.deadline_at
       where s.tournament_id=t.id and s.candidate_id=slot.candidate_id;
   end if;
   -- Uncontested local evidence may be auto-confirmed only under a new,
   -- explicitly agreed review-timeout rule. It is not sensor verification.
   if t.race_rules ? 'reviewHours' then
     update private.athlth_shared_event_scores r set state='approved',auto_approved=true
     where r.tournament_id=t.id and r.candidate_id=slot.candidate_id and r.state='submitted'
       and r.submitted_at+make_interval(hours=>(t.race_rules->>'reviewHours')::integer)<=current_time_at
       and not exists(select 1 from private.athlth_manual_distance_reports md
          where (md.tournament_id,md.candidate_id,md.user_id)=(r.tournament_id,r.candidate_id,r.user_id));
     if found then insert into public.athlth_tournament_audit(tournament_id,event,info)
       values(t.id,'exercise_review_timeout',jsonb_build_object('candidate',slot.candidate_id)); end if;
   end if;
   -- Unanswered manual corrections expire without awarding points.
   with expired as (
     update private.athlth_shared_event_scores r set state='missed',score=null,evidence_note=null,source_workout_id=null
     from private.athlth_manual_distance_reports md
     where r.tournament_id=t.id and r.candidate_id=slot.candidate_id and r.state='submitted'
       and (md.tournament_id,md.candidate_id,md.user_id)=(r.tournament_id,r.candidate_id,r.user_id)
       and md.expires_at<=current_time_at
     returning r.tournament_id,r.candidate_id,r.user_id
   )
   update private.athlth_manual_distance_reports md set photo=null from expired x
    where (md.tournament_id,md.candidate_id,md.user_id)=(x.tournament_id,x.candidate_id,x.user_id);
   if slot.deadline_at<=current_time_at or cap<=current_time_at then
     insert into private.athlth_shared_event_scores(tournament_id,candidate_id,user_id,state)
     select t.id,slot.candidate_id,e.user_id,'missed' from public.athlth_tournament_entries e
      where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
     on conflict(tournament_id,candidate_id,user_id) do update set state='missed',score=null,evidence_note=null,source_workout_id=null
        where private.athlth_shared_event_scores.state='rejected';
   end if;
   if not exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
       and not exists(select 1 from private.athlth_shared_event_scores r where r.tournament_id=t.id and r.candidate_id=slot.candidate_id and r.user_id=e.user_id and r.state in ('approved','missed'))) then
     update private.athlth_shared_event_slots s set closed_at=current_time_at where s.tournament_id=t.id and s.candidate_id=slot.candidate_id;
   end if;
 end loop;
 if not exists(select 1 from private.athlth_shared_event_slots s where s.tournament_id=t.id and s.closed_at is null)
    and exists(select 1 from private.athlth_shared_event_slots s where s.tournament_id=t.id) then
   select count(*) into athlete_count from public.athlth_tournament_entries e where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null;
   if not exists(select 1 from private.athlth_shared_event_scores r where r.tournament_id=t.id and r.state='approved') then
      update public.athlth_tournaments set status='cancelled',completed_at=current_time_at where id=t.id;
   else
      with per_exercise as (
       select d.candidate_id,d.metric,coalesce(c.activity_template_id,c.exercise_id) exercise_id,
              jsonb_object_agg(r.user_id::text,r.score) scores
       from private.athlth_shared_event_scores r
       join private.athlth_single_event_exercise_definitions(t.id) d on d.candidate_id=r.candidate_id
       join public.athlth_tournament_exercise_candidates c on c.id=d.candidate_id
       join public.athlth_tournament_entries e on e.tournament_id=r.tournament_id and e.user_id=r.user_id
       where r.tournament_id=t.id and r.state='approved' and e.response='accepted' and e.removed_at is null
       group by d.candidate_id,d.metric,c.activity_template_id,c.exercise_id
      ), totals as (
       select pts.user_id,sum(pts.points) as points,
              coalesce(jsonb_object_agg(x.candidate_id::text,x.scores->pts.user_id::text)
                filter (where (select count(*) from jsonb_object_keys(x.scores))=athlete_count),'{}'::jsonb) as scores
       from per_exercise x cross join lateral private.athlth_exercise_points(t.race_rules,x.metric,x.exercise_id,x.scores,athlete_count) pts
       group by pts.user_id
      )
      insert into public.athlth_tournament_single_event_results(tournament_id,user_id,reported_score,evidence_note,exercise_scores,review_status,submitted_at)
      select t.id,e.user_id,coalesce(x.points,0),'Individuelle øvelsesresultater',coalesce(x.scores,'{}'::jsonb),'approved',current_time_at
      from public.athlth_tournament_entries e left join totals x on x.user_id=e.user_id
      where e.tournament_id=t.id and e.response='accepted' and e.removed_at is null
      on conflict(tournament_id,user_id) do nothing;
      update public.athlth_tournaments set status='completed',completed_at=current_time_at where id=t.id;
   end if;
   insert into public.athlth_tournament_audit(tournament_id,actor_id,event) values(t.id,t.owner_id,'single_event_exercises_closed');
 end if;
end;$function$;

CREATE OR REPLACE FUNCTION public.athlth_shared_event_review(p_tournament uuid, p_candidate uuid, p_athlete uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.athlth_tournaments%rowtype; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Sign in required'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament for update;
 if not found or t.status<>'active' or t.race_rules->>'exerciseScoringVersion' is distinct from '2'
 then raise exception 'Competition is not active'; end if;
 if exists(select 1 from private.athlth_manual_distance_reports md
   where md.tournament_id=t.id and md.candidate_id=p_candidate and md.user_id=p_athlete) then
   perform private.athlth_review_manual_distance(t.id,p_candidate,p_athlete,p_approve);
   return;
 end if;
 if t.race_rules->>'duelMode'='true' then
   if actor=p_athlete or not exists(select 1 from public.athlth_tournament_entries e
      where e.tournament_id=t.id and e.user_id=actor and e.response='accepted' and e.removed_at is null)
   or not exists(select 1 from private.athlth_shared_event_scores own where own.tournament_id=t.id
      and own.candidate_id=p_candidate and own.user_id=actor and own.state in ('submitted','approved','missed'))
   then raise exception 'Submit your own result before reviewing your opponent'; end if;
 elsif actor<>t.owner_id then raise exception 'Only the organizer can review'; end if;
 if exists(select 1 from private.athlth_single_event_exercise_definitions(t.id) d
       where d.candidate_id=p_candidate)
    and exists(select 1 from public.athlth_tournament_entries participant
       where participant.tournament_id=t.id and participant.response='accepted' and participant.removed_at is null
         and not exists(select 1 from private.athlth_shared_event_scores finished
           where finished.tournament_id=t.id and finished.candidate_id=p_candidate and finished.user_id=participant.user_id
             and finished.state in ('submitted','approved') and finished.score is not null))
 then raise exception 'All athletes must submit before exercise results are reviewed'; end if;
 update private.athlth_shared_event_scores r set state=case when p_approve then 'approved' else 'rejected' end
 where r.tournament_id=t.id and r.candidate_id=p_candidate and r.user_id=p_athlete and r.state='submitted';
 if not found then raise exception 'No pending result'; end if;
 perform private.athlth_shared_event_tick(t.id);
end;$function$;

CREATE OR REPLACE FUNCTION public.athlth_competition_submit_local_measurement(p_tournament uuid, p_user uuid, p_target uuid, p_workout uuid, p_score numeric, p_started timestamp with time zone, p_ended timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d record; is_single boolean; measurement_key text; unit_label text; note text;
begin
 if auth.uid() is null or auth.uid() is distinct from p_user or p_workout is null then raise exception 'Not authorized'; end if;
 -- The existing submission RPCs recheck membership and deadlines under lock.
 select * into d from public.athlth_competition_local_targets(p_tournament,p_user) x where x.target_id=p_target;
 if not found or d.progress<>'pending' then return false; end if;
 -- Strength competitions use athlete-entered or explicitly confirmed
 -- measurements. Discard old queued automatic submissions safely.
 if d.activity='strength' then return false; end if;
 if d.metric='duration' and exists(select 1 from public.athlth_tournaments t
    where t.id=p_tournament and t.single_event_mode and t.race_rules->>'manualDistanceReview'='true')
 then return false; end if;
 if p_started is null or p_ended is null or p_started<d.opens_at or p_ended>d.deadline_at or p_ended>clock_timestamp() or p_ended<=p_started
   or p_score is null or p_score not between 0 and 100000000
   or (d.metric='distance' and p_score<=0)
   or (d.metric='repetitions' and trunc(p_score)<>p_score)
 then raise exception 'Invalid local measurement'; end if;
 if d.activity in ('running','walking') and d.metric in ('distance','duration') and d.target_value is not null then
   measurement_key:='cardio:'||d.activity;
 elsif d.activity='strength' and d.library_exercise_id is not null and d.metric in ('repetitions','time') then
   measurement_key:='strength:'||d.library_exercise_id::text;
 else raise exception 'Exercise requires manual reporting'; end if;
 insert into private.athlth_competition_local_measurements(tournament_id,user_id,workout_id,measurement_key,target_id)
 values(p_tournament,p_user,p_workout,measurement_key,p_target) on conflict do nothing;
 if not found then return false; end if;
 unit_label:=case d.metric when 'distance' then 'sek' when 'duration' then 'm' when 'time' then 'sek' else 'repetisjoner' end;
 note:='Automatisk innsending fra lokal treningsregistrering (ikke serververifisert): '||p_score::text||' '||unit_label;
 select single_event_mode into is_single from public.athlth_tournaments where id=p_tournament;
 if is_single then
   perform public.athlth_shared_event_submit(p_tournament,d.candidate_id,p_score,note,null);
 else
   if exists(select 1 from public.athlth_tournaments t where t.id=p_tournament and t.race_rules ? 'scoringMode') then
     perform public.athlth_tournament_submit_measured_exercise(p_target,p_score,note);
   else
     perform public.athlth_tournament_complete_exercise(p_target,note,null);
   end if;
 end if;
 return true;
end;$function$;

create or replace function private.athlth_manual_distance_cleanup()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status in ('completed','cancelled') and old.status is distinct from new.status then
 update private.athlth_manual_distance_reports set photo=null where tournament_id=new.id and photo is not null;
 end if;
 return new;
end;$$;
revoke all on function private.athlth_manual_distance_cleanup() from public,anon,authenticated;
create trigger athlth_manual_distance_cleanup after update of status on public.athlth_tournaments
for each row execute function private.athlth_manual_distance_cleanup();

-- Enable only after database regression tests pass. Photo stays independently gated.
create or replace function public.athlth_manual_distance_review_available()
returns boolean language sql stable security invoker set search_path='' as $$ select auth.uid() is not null $$;
revoke all on function public.athlth_manual_distance_review_available() from public,anon,authenticated;
grant execute on function public.athlth_manual_distance_review_available() to authenticated;

-- Photo upload is independently disabled until a moderation service validates
-- the content and re-encodes it server-side. Do not expose a positive capability yet.
create or replace function public.athlth_manual_distance_photo_available()
returns boolean language sql stable security invoker set search_path='' as $$ select false $$;
revoke all on function public.athlth_manual_distance_photo_available() from public,anon,authenticated;
grant execute on function public.athlth_manual_distance_photo_available() to authenticated;
