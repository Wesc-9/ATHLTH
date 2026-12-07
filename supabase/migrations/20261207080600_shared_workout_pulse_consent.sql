-- Heart rate requires separate per-workout opt-in. The existing
-- participant RLS and serialized consent trigger remain authoritative.
alter table public.shared_workout_detail_consents
 add column share_pulse boolean not null default false;

create function public.shared_workout_pulse_allowed(p_session_id uuid)
returns boolean language sql stable security invoker set search_path='' as $pulse$
 select coalesce((select c.share_pulse from public.shared_workout_detail_consents c
 where c.source_id=public.shared_workout_consent_source(p_session_id) and c.user_id=auth.uid()),false)
$pulse$;
revoke all on function public.shared_workout_pulse_allowed(uuid) from public,anon,authenticated;
grant execute on function public.shared_workout_pulse_allowed(uuid) to authenticated;

-- Merge one preference without overwriting a concurrent change on another device.
create function public.set_shared_workout_detail_preferences(p_source_id uuid,p_details boolean,p_pulse boolean)
returns void language plpgsql security invoker set search_path='' as $prefs$
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501'; end if;
 insert into public.shared_workout_detail_consents(source_id,user_id,share_details,share_pulse)
 values(p_source_id,auth.uid(),coalesce(p_details,false),coalesce(p_pulse,false))
 on conflict(source_id,user_id) do update set
 share_details=coalesce(p_details,shared_workout_detail_consents.share_details),
 share_pulse=coalesce(p_pulse,shared_workout_detail_consents.share_pulse);
end
$prefs$;
revoke all on function public.set_shared_workout_detail_preferences(uuid,boolean,boolean) from public,anon,authenticated;
grant execute on function public.set_shared_workout_detail_preferences(uuid,boolean,boolean) to authenticated;

create or replace function private.enforce_shared_strength_details()
returns trigger language plpgsql security definer set search_path='' as $f$
declare src uuid; allowed boolean; pulse_allowed boolean;
begin
 src:=private.shared_workout_source(new.session_id);
 perform pg_advisory_xact_lock(hashtextextended(src::text||new.user_id::text,0));
 select share_details,share_pulse into allowed,pulse_allowed from public.shared_workout_detail_consents
 where source_id=src and user_id=new.user_id;
 if not coalesce(allowed,false) then new.payload:=private.redact_shared_strength_details(new.payload); end if;
 if not coalesce(pulse_allowed,false)
    or not exists(select 1 from public.social_workout_participants p
       where p.session_id=new.session_id and p.user_id=new.user_id
         and p.state in ('creator','accepted') and p.workout_started_at is not null
         and p.workout_finished_at is null and p.launch_failed_at is null)
    or jsonb_typeof(new.payload->'heartRateBPM') is distinct from 'number'
 then new.payload:=new.payload-'heartRateBPM';
 elsif (new.payload->>'heartRateBPM')::numeric not between 25 and 250
 then new.payload:=new.payload-'heartRateBPM'; end if;
 return new;
end
$f$;
create or replace function private.scrub_revoked_shared_details()
returns trigger language plpgsql security definer set search_path='' as $f$
begin
 if not new.share_details or not new.share_pulse then
 update public.social_workout_live_states l set payload=
 case when not new.share_pulse then
   (case when not new.share_details then private.redact_shared_strength_details(l.payload) else l.payload end)-'heartRateBPM'
 else private.redact_shared_strength_details(l.payload) end
 where l.user_id=new.user_id and private.shared_workout_source(l.session_id)=new.source_id;
 end if;
 return new;
end
$f$;
-- Strip residual live pulse on completion, even when consent stays enabled.
create function private.clear_shared_finished_pulse()
returns trigger language plpgsql security definer set search_path='' as $done$
begin
 if new.workout_finished_at is not null and old.workout_finished_at is null then
 update public.social_workout_live_states set payload=payload-'heartRateBPM'
 where session_id=new.session_id and user_id=new.user_id and payload ? 'heartRateBPM';
 end if;
 return new;
end
$done$;
revoke all on function private.clear_shared_finished_pulse() from public,anon,authenticated;
create trigger clear_shared_finished_pulse after update of workout_finished_at
 on public.social_workout_participants for each row execute function private.clear_shared_finished_pulse();
