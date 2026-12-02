-- Universal competition progress workers and RPC permissions.
do $test$
begin
 if not exists(select 1 from cron.job where jobname='athlth-competition-progress-tick' and active) then
   raise exception 'Competition progression monitor missing';
 end if;
 if exists(select 1 from pg_class where relnamespace='private'::regnamespace and relname in ('athlth_shared_event_slots','athlth_shared_event_scores') and
   (not relrowsecurity or has_table_privilege('authenticated',oid,'SELECT') or has_table_privilege('authenticated',oid,'INSERT'))) then
   raise exception 'Shared exercise results bypass access controls';
 end if;
 if has_function_privilege('anon','public.athlth_shared_event_state(uuid)','EXECUTE')
   or has_function_privilege('anon','public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid)','EXECUTE')
   or has_function_privilege('anon','public.athlth_shared_event_review(uuid,uuid,uuid,boolean)','EXECUTE')
   or has_function_privilege('authenticated','private.athlth_shared_event_tick(uuid)','EXECUTE') then
   raise exception 'Unauthorized competition execution privilege';
 end if;
 if private.athlth_shared_event_gap('month',1)<>interval '1 month' or private.athlth_shared_event_gap('minute',15)<>interval '15 minutes' then
   raise exception 'Incorrect shared exercise intervals';
 end if;
end;$test$;

-- Ensure ordinary table access cannot bypass the result-display RPCs.
do $test$
begin
 if not exists(select 1 from pg_policies where schemaname='public'
   and tablename='athlth_tournament_exercise_completions'
   and policyname='strength_completion_sealed_until_both_submit' and permissive='RESTRICTIVE') then
   raise exception 'Strength match result sealing policy missing';
 end if;
 if not exists(select 1 from pg_policies where schemaname='public'
   and tablename='athlth_tournament_single_event_results'
   and policyname='strength_legacy_results_sealed_until_all_submit' and permissive='RESTRICTIVE') then
   raise exception 'Legacy strength result sealing policy missing';
 end if;
 if has_function_privilege('anon','private.athlth_strength_slot_result_released(uuid)','EXECUTE')
   or has_function_privilege('anon','private.athlth_legacy_strength_results_released(uuid)','EXECUTE') then
   raise exception 'Anonymous result seal access';
 end if;
end;$test$;

-- Manual report RPCs must keep explicit authentication checks and private implementation.
do $test$
begin
 if has_function_privilege('anon','public.athlth_shared_event_submit_manual_strength(uuid,uuid,jsonb,text)','EXECUTE')
 or has_function_privilege('authenticated','private.athlth_shared_event_submit_impl(uuid,uuid,numeric,text,uuid,jsonb)','EXECUTE')
 or position('auth.uid()' in pg_get_functiondef('public.athlth_shared_event_submit_manual_strength(uuid,uuid,jsonb,text)'::regprocedure))=0
 or position('auth.uid()' in pg_get_functiondef('public.athlth_shared_event_submit(uuid,uuid,numeric,text,uuid)'::regprocedure))=0 then raise exception 'Manual report authentication contract'; end if;
 if position('case when all_done then r.pos end' in pg_get_functiondef('public.athlth_tournament_single_event_status(uuid)'::regprocedure))=0 then raise exception 'Hidden rank ordering'; end if;
end;$test$;
