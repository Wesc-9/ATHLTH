-- Agreed countdowns use the server's existing responded_at timestamp.
-- No recorder mutation and no new data access path.
alter table public.shared_workout_actions drop constraint shared_workout_actions_kind_check;
alter table public.shared_workout_actions add constraint shared_workout_actions_kind_check
 check(kind in ('sync','station','exercise','competition','clock'));
create unique index shared_one_clock_per_room on public.shared_workout_actions(session_id)
 where kind='clock' and status in ('pending','accepted');
create or replace function private.guard_shared_action()
returns trigger language plpgsql security definer set search_path='' as $action$
declare actor uuid:=auth.uid(); count_order integer;
begin
 if actor is null or not private.shared_action_pair(new.source_id,new.session_id,actor,
     case when actor=new.sender_id then new.recipient_id else new.sender_id end)
 then raise exception 'Shared workout membership required' using errcode='42501'; end if;
 if tg_op='UPDATE' then
   if (to_jsonb(new)-'status'-'responded_at') is distinct from (to_jsonb(old)-'status'-'responded_at') then
     raise exception 'Request is immutable' using errcode='42501'; end if;
   if not ((old.status='pending' and new.status in ('accepted','declined') and actor=old.recipient_id)
        or (new.status='cancelled' and (old.status='pending' or (old.kind in ('sync','station','clock') and old.status='accepted'))))
   then raise exception 'Invalid response' using errcode='42501'; end if;
   new.responded_at=clock_timestamp();
   if new.status in ('cancelled','declined') then return new; end if;
 else
   if new.sender_id<>actor or new.status<>'pending' then raise exception 'Invalid request' using errcode='42501'; end if;
   if char_length(btrim(coalesce(new.payload->>'title',''))) not between 1 and 120 then raise exception 'Invalid title'; end if;
 end if;
 if new.session_id is not null then
   if not exists(select 1 from public.social_workout_sessions s where s.id=new.session_id and s.status='active')
      or not exists(select 1 from public.social_workout_participants p where p.session_id=new.session_id and p.user_id=actor and p.workout_started_at is not null and p.workout_finished_at is null)
   then raise exception 'An active recording is required' using errcode='42501'; end if;
 end if;
 if new.kind in ('sync','station') then
   if jsonb_typeof(new.payload->'order') is distinct from 'array' then raise exception 'Invalid order'; end if;
   count_order:=jsonb_array_length(new.payload->'order');
   if count_order not between 1 and 150 or (new.kind='station' and count_order<>1)
      or exists(select 1 from jsonb_array_elements_text(new.payload->'order') v where not pg_input_is_valid(v,'uuid'))
      or count_order<>(select count(distinct v) from jsonb_array_elements_text(new.payload->'order') v)
      or not exists(select 1 from public.social_workout_participants p
        where p.session_id=new.session_id and p.user_id=case when actor=new.sender_id then new.recipient_id else new.sender_id end
        and p.workout_started_at is not null and p.workout_finished_at is null)
   then raise exception 'Both athletes must be recording and the order must be valid'; end if;
   if exists (
     select 1 from jsonb_array_elements_text(new.payload->'order') occurrence
     cross join (values(new.sender_id),(new.recipient_id)) as athletes(uid)
     where not exists (
       select 1 from public.social_workout_live_states l
       cross join lateral jsonb_array_elements(case when jsonb_typeof(l.payload->'exercises')='array'
         then l.payload->'exercises' else '[]'::jsonb end) e
       where l.session_id=new.session_id and l.user_id=athletes.uid
       and l.updated_at>=clock_timestamp()-interval '30 seconds'
       and lower(e->>'occurrenceID')=lower(occurrence)
       and exists(select 1 from jsonb_array_elements(case when jsonb_typeof(e->'sets')='array'
         then e->'sets' else '[]'::jsonb end) st where st->>'completed'='false')
     )
   ) then raise exception 'The shared exercise order is no longer available'; end if;
 elsif new.kind='clock' then
   if not pg_input_is_valid(coalesce(new.payload->>'duration',''),'integer')
   then raise exception 'Invalid clock duration'; end if;
   if (new.payload->>'duration')::integer not between 5 and 7200
      or not exists(select 1 from public.social_workout_participants p
        where p.session_id=new.session_id
          and p.user_id=case when actor=new.sender_id then new.recipient_id else new.sender_id end
          and p.state in ('creator','accepted')
          and p.workout_started_at is not null and p.workout_finished_at is null)
   then raise exception 'Both athletes must be recording and the clock duration must be valid'; end if;
 elsif new.kind='exercise' then
   if not pg_input_is_valid(coalesce(new.payload->>'exerciseID',''),'uuid')
      or not pg_input_is_valid(coalesce(new.payload->>'sets',''),'integer') then raise exception 'Invalid exercise'; end if;
   if (new.payload->>'sets')::integer not between 1 and 50 then raise exception 'Invalid set count'; end if;
   if coalesce(new.payload->>'targetKind','') not in ('reps','time') then raise exception 'Invalid exercise target'; end if;
   if new.payload ? 'reps' and (not pg_input_is_valid(new.payload->>'reps','integer')
      or (new.payload->>'reps')::integer not between 1 and 10000) then raise exception 'Invalid repetitions'; end if;
   if new.payload ? 'duration' and (not pg_input_is_valid(new.payload->>'duration','integer')
      or (new.payload->>'duration')::integer not between 1 and 7200) then raise exception 'Invalid duration'; end if;
   if new.payload ? 'rest' and (not pg_input_is_valid(new.payload->>'rest','integer')
      or (new.payload->>'rest')::integer not between 0 and 3600) then raise exception 'Invalid rest'; end if;
   if new.payload ? 'warmUpSets' and (not pg_input_is_valid(new.payload->>'warmUpSets','integer')
      or (new.payload->>'warmUpSets')::integer not between 0 and (new.payload->>'sets')::integer) then raise exception 'Invalid warm-up sets'; end if;
 elsif new.kind='competition' then
   if coalesce(new.payload->>'metric','') not in ('reps','time','weight','volume','distance','precision','cooperative')
   then raise exception 'Invalid scoring metric'; end if;
   if new.payload->>'metric' in ('precision','cooperative') then
      if not pg_input_is_valid(coalesce(new.payload->>'target',''),'double precision') then raise exception 'Target required'; end if;
      if (new.payload->>'target')::double precision not between 0.01 and 1000000 then raise exception 'Invalid target'; end if;
   end if;
 end if;
 return new;
end;
$action$;
