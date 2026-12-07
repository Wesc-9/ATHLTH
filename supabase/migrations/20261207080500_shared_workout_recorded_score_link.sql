-- The optional exercise occurrence is an immutable, explicitly agreed
-- scoring source. The submitted result remains athlete-confirmed, not
-- automatically verified competition evidence.
create function private.guard_shared_competition_occurrence()
returns trigger language plpgsql security definer set search_path='' as $linked$
begin
 if not (new.payload ? 'competitionOccurrenceID') then return new; end if;
 if new.kind<>'competition' or new.session_id is null
    or coalesce(new.payload->>'metric','') not in ('reps','time','weight','volume')
    or not pg_input_is_valid(coalesce(new.payload->>'competitionOccurrenceID',''),'uuid')
 then raise exception 'Invalid linked competition exercise'; end if;
 if exists (
  select 1 from (values(new.sender_id),(new.recipient_id)) as athlete(uid)
  where not exists (
   select 1 from public.social_workout_live_states l
   cross join lateral jsonb_array_elements(case when jsonb_typeof(l.payload->'exercises')='array'
    then l.payload->'exercises' else '[]'::jsonb end) e
   where l.session_id=new.session_id and l.user_id=athlete.uid
   and l.updated_at>=clock_timestamp()-interval '30 seconds'
   and lower(e->>'occurrenceID')=lower(new.payload->>'competitionOccurrenceID')
  )
 ) then raise exception 'Linked exercise must exist in both workouts'; end if;
 return new;
end
$linked$;
revoke all on function private.guard_shared_competition_occurrence() from public,anon,authenticated;
create trigger guard_shared_competition_occurrence before insert
 on public.shared_workout_actions for each row execute function private.guard_shared_competition_occurrence();
