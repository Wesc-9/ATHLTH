-- Private, per-occurrence consent; never trust UI-only filtering.
create table public.shared_workout_detail_consents (
 source_id uuid not null,
 user_id uuid not null references auth.users(id) on delete cascade,
 share_details boolean not null default false,
 primary key(source_id,user_id)
);
alter table public.shared_workout_detail_consents enable row level security;
revoke all on public.shared_workout_detail_consents from public,anon,authenticated;
grant select,insert,update on public.shared_workout_detail_consents to authenticated;
create function private.shared_workout_source(p_session_id uuid)
returns uuid language sql stable security definer set search_path='' as $f$
 select case when pg_input_is_valid(coalesce(s.invite_payload #>> '{workout,id}',''),'uuid')
 then (s.invite_payload #>> '{workout,id}')::uuid else s.id end
 from public.social_workout_sessions s where s.id=p_session_id
$f$;
revoke all on function private.shared_workout_source(uuid) from public,anon,authenticated;
create function public.shared_workout_consent_source(p_session_id uuid)
returns uuid language sql stable security invoker set search_path='' as $f$
 select case when pg_input_is_valid(coalesce(s.invite_payload #>> '{workout,id}',''),'uuid')
 then (s.invite_payload #>> '{workout,id}')::uuid else s.id end
 from public.social_workout_sessions s
 where s.id=p_session_id and exists(select 1 from public.social_workout_participants p
 where p.session_id=s.id and p.user_id=auth.uid() and p.state in ('creator','accepted'))
$f$;
revoke all on function public.shared_workout_consent_source(uuid) from public,anon,authenticated;
grant execute on function public.shared_workout_consent_source(uuid) to authenticated;
create policy detail_consent_read on public.shared_workout_detail_consents for select to authenticated
 using(user_id=(select auth.uid()));
create policy detail_consent_insert on public.shared_workout_detail_consents for insert to authenticated
 with check(user_id=(select auth.uid()) and (
 exists(select 1 from public.social_workout_draft_lobbies d where d.source_workout_id=source_id
 and d.cancelled_at is null and auth.uid() in (d.owner_id,d.partner_id))
 or exists(select 1 from public.social_workout_sessions s join public.social_workout_participants p on p.session_id=s.id
 where p.user_id=auth.uid() and p.state in ('creator','accepted')
 and public.shared_workout_consent_source(s.id)=source_id)));
create policy detail_consent_update on public.shared_workout_detail_consents for update to authenticated
 using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
-- Scrub only set result/target values; counts and current exercise remain visible.
create function private.redact_shared_strength_details(p jsonb)
returns jsonb language sql immutable set search_path='' as $f$
 select case when jsonb_typeof(p->'exercises')='array' then
 jsonb_set(p,'{exercises}',coalesce((
 select jsonb_agg(case when jsonb_typeof(e->'sets')='array' then
 jsonb_set(e,'{sets}',coalesce((select jsonb_agg(
 st - 'reps' - 'weightKilograms' - 'plannedReps' - 'plannedWeightKilograms' - 'durationSeconds'
 order by si) from jsonb_array_elements(e->'sets') with ordinality as sets(st,si)),'[]'::jsonb))
 else e end order by ei)
 from jsonb_array_elements(p->'exercises') with ordinality as exercises(e,ei)),'[]'::jsonb))
 else p end
$f$;
revoke all on function private.redact_shared_strength_details(jsonb) from public,anon,authenticated;
create function private.enforce_shared_strength_details()
returns trigger language plpgsql security definer set search_path='' as $f$
declare src uuid; allowed boolean;
begin
 src:=private.shared_workout_source(new.session_id);
 perform pg_advisory_xact_lock(hashtextextended(src::text||new.user_id::text,0));
 select share_details into allowed from public.shared_workout_detail_consents
 where source_id=src and user_id=new.user_id;
 if not coalesce(allowed,false) then new.payload:=private.redact_shared_strength_details(new.payload); end if;
 return new;
end
$f$;
revoke all on function private.enforce_shared_strength_details() from public,anon,authenticated;
create trigger enforce_shared_strength_details before insert or update of payload
 on public.social_workout_live_states for each row execute function private.enforce_shared_strength_details();
-- Serialize consent writes with incoming live samples, and scrub existing stored details on revocation.
create function private.lock_shared_detail_consent()
returns trigger language plpgsql security definer set search_path='' as $f$
begin
 if tg_op='UPDATE' and (old.source_id<>new.source_id or old.user_id<>new.user_id) then
 raise exception 'Consent identity is immutable' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(new.source_id::text||new.user_id::text,0));
 return new;
end
$f$;
create function private.scrub_revoked_shared_details()
returns trigger language plpgsql security definer set search_path='' as $f$
begin
 if not new.share_details then
 update public.social_workout_live_states l set payload=private.redact_shared_strength_details(l.payload)
 where l.user_id=new.user_id and private.shared_workout_source(l.session_id)=new.source_id;
 end if;
 return new;
end
$f$;
revoke all on function private.lock_shared_detail_consent() from public,anon,authenticated;
revoke all on function private.scrub_revoked_shared_details() from public,anon,authenticated;
create trigger lock_shared_detail_consent before insert or update on public.shared_workout_detail_consents
 for each row execute function private.lock_shared_detail_consent();
create trigger scrub_revoked_shared_details after insert or update on public.shared_workout_detail_consents
 for each row execute function private.scrub_revoked_shared_details();
update public.social_workout_live_states set payload=private.redact_shared_strength_details(payload);


create function public.shared_workout_details_allowed(p_session_id uuid)
returns boolean language sql stable security invoker set search_path='' as $allow$
 select coalesce((select c.share_details from public.shared_workout_detail_consents c
 where c.source_id=public.shared_workout_consent_source(p_session_id) and c.user_id=auth.uid()),false)
$allow$;
revoke all on function public.shared_workout_details_allowed(uuid) from public,anon,authenticated;
grant execute on function public.shared_workout_details_allowed(uuid) to authenticated;


-- A block or removal from the room also revokes access to live data.
create function private.shared_live_state_readable(sid uuid, owner_id uuid)
returns boolean language sql stable security definer set search_path='' as $read$
 select auth.uid() is not null and (auth.uid()=owner_id or not private.is_blocked(owner_id))
 and exists(select 1 from public.social_workout_participants p where p.session_id=sid and p.user_id=auth.uid()
   and p.state in ('creator','accepted'))
 and exists(select 1 from public.social_workout_participants p where p.session_id=sid and p.user_id=owner_id
   and p.state in ('creator','accepted'))
$read$;
revoke all on function private.shared_live_state_readable(uuid,uuid) from public,anon,authenticated;
grant execute on function private.shared_live_state_readable(uuid,uuid) to authenticated;
drop policy if exists social_workout_live_states_read on public.social_workout_live_states;
create policy social_workout_live_states_read on public.social_workout_live_states for select to authenticated
 using(private.shared_live_state_readable(session_id,user_id));
