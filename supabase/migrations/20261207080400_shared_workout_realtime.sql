-- No raw publication of actions, reactions or score rows: deleted records
-- cannot be checked by Postgres Changes RLS. Broadcast only empty invalidation
-- hints on per-account private topics, then re-read the exact scope under RLS.
create policy athlth_shared_broadcast_receive_own
 on realtime.messages for select to authenticated using (
 extension='broadcast' and (select auth.uid()) is not null
 and (select realtime.topic()) like 'athlth-shared:' || (select auth.uid())::text || ':%');

create function private.signal_shared_workout_actions()
returns trigger language plpgsql security definer set search_path='' as $signal$
declare r public.shared_workout_actions%rowtype; uid uuid; surface text;
begin
 if tg_op='DELETE' then r:=old; else r:=new; end if;
 if tg_op='UPDATE' and old.status is not distinct from new.status then return new; end if;
 if auth.uid() is not null and auth.uid() not in (r.sender_id,r.recipient_id) then
  if tg_op='DELETE' then return old; else return new; end if;
 end if;
 begin
  foreach uid in array array[r.sender_id,r.recipient_id] loop
   foreach surface in array array['actions-strip','actions-panel'] loop
    perform realtime.send('{}'::jsonb,'refresh',
     'athlth-shared:'||uid::text||':'||surface||':'||r.source_id::text,true);
   end loop;
  end loop;
 exception when others then raise warning 'Shared workout action invalidation unavailable';
 end;
 if tg_op='DELETE' then return old; else return new; end if;
end
$signal$;
revoke all on function private.signal_shared_workout_actions() from public,anon,authenticated;
create trigger signal_shared_workout_actions after insert or update of status or delete
 on public.shared_workout_actions for each row execute function private.signal_shared_workout_actions();

create function private.signal_workout_social_reactions()
returns trigger language plpgsql security definer set search_path='' as $signal$
declare r public.workout_social_reactions%rowtype; uid uuid;
begin
 if tg_op='DELETE' then r:=old; else r:=new; end if;
 if tg_op='UPDATE' and old.emoji is not distinct from new.emoji then return new; end if;
 if auth.uid() is distinct from r.actor_id then
  if tg_op='DELETE' then return old; else return new; end if;
 end if;
 begin
  if r.scope='shared' then
   for uid in select p.user_id from public.social_workout_participants p
    where p.session_id=r.context_id and p.state in ('creator','accepted')
      and (p.user_id=r.actor_id or p.user_id=r.target_user_id)
      and (p.user_id=r.actor_id or not private.is_blocked(p.user_id))
   loop
    perform realtime.send('{}'::jsonb,'refresh',
     'athlth-shared:'||uid::text||':reactions-shared:'||r.context_id::text,true);
   end loop;
  elsif r.scope='arena' then
   for uid in select m.user_id from public.arena_series_members m
    where m.series_id=r.context_id and m.response='accepted'
      and (m.user_id=r.actor_id or not private.is_blocked(m.user_id))
   loop
    perform realtime.send('{}'::jsonb,'refresh',
     'athlth-shared:'||uid::text||':reactions-arena:'||r.context_id::text,true);
   end loop;
  end if;
 exception when others then raise warning 'Workout reaction invalidation unavailable';
 end;
 if tg_op='DELETE' then return old; else return new; end if;
end
$signal$;
revoke all on function private.signal_workout_social_reactions() from public,anon,authenticated;
create trigger signal_workout_social_reactions after insert or update of emoji or delete
 on public.workout_social_reactions for each row execute function private.signal_workout_social_reactions();
