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
