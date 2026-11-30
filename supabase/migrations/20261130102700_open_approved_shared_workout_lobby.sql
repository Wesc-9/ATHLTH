-- Atomically open/reuse the approved draft's live lobby. Keep existing
-- RLS and participant triggers in force; no privileged invitation writes.
create function public.open_approved_shared_workout_lobby(
 p_source uuid, p_payload jsonb, p_creator_name text, p_creator_username text,
 p_partner_id uuid, p_partner_name text, p_partner_username text
) returns uuid language plpgsql security invoker set search_path='' as $$
declare
 d public.social_workout_draft_lobbies%rowtype;
 snapshot jsonb;
 result_id uuid;
 caller uuid := auth.uid();
begin
 if caller is null then raise exception 'Sign in required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_source::text, 73951));
 select * into d from public.social_workout_draft_lobbies where source_workout_id=p_source;
 if not found or d.owner_id is distinct from caller or d.partner_id is distinct from p_partner_id
   or d.cancelled_at is not null or d.proposed_start is not null
   or d.owner_approved_revision is distinct from d.revision
   or d.partner_approved_revision is distinct from d.revision
   or public.social_workout_pace_gate(p_source) <> 'ready'
 then raise exception 'Approved shared workout unavailable' using errcode='42501'; end if;
 snapshot := d.workout_snapshot::jsonb;
 if (snapshot->>'id')::uuid is distinct from p_source
   or (p_payload #>> '{workout,id}')::uuid is distinct from p_source
   or p_payload->>'participationMode' is distinct from d.participation_mode
   or snapshot->>'title' is null or snapshot->>'kind' is null
 then raise exception 'Invalid shared workout payload'; end if;
 -- A member may have opened this lobby on another device in the meantime.
 select s.id into result_id from public.social_workout_sessions s
 where s.creator_id=caller and s.status='active'
   and (s.invite_payload #>> '{workout,id}')::uuid=p_source
 order by s.created_at desc limit 1;
 if result_id is not null then return result_id; end if;
 result_id := gen_random_uuid();
 insert into public.social_workout_sessions(id,creator_id,title,workout_kind,status,started_at,invite_payload)
 values(result_id,caller,snapshot->>'title',snapshot->>'kind','active',now(),
   p_payload || jsonb_build_object('workout',snapshot,'participationMode',d.participation_mode,
                                 'maxParticipants',2,'startIndependently',false));
 insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot,username_snapshot,responded_at)
 values(result_id,caller,caller,'creator',p_creator_name,p_creator_username,now()),
       (result_id,d.partner_id,caller,'invited',p_partner_name,p_partner_username,null);
 return result_id;
end;
$$;
revoke all on function public.open_approved_shared_workout_lobby(uuid,jsonb,text,text,uuid,text,text) from public,anon,authenticated;
grant execute on function public.open_approved_shared_workout_lobby(uuid,jsonb,text,text,uuid,text,text) to authenticated;
-- Protect against a concurrent legacy client still using direct session inserts.
create function private.guard_duplicate_approved_shared_lobby()
returns trigger language plpgsql security invoker set search_path='' as $$
declare source_id uuid;
begin
 if new.status <> 'active' or new.invite_payload #>> '{workout,id}' is null then return new; end if;
 source_id := (new.invite_payload #>> '{workout,id}')::uuid;
 if not exists(select 1 from public.social_workout_draft_lobbies d where d.source_workout_id=source_id and d.owner_id=new.creator_id)
 then return new; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(source_id::text,73951));
 if exists(select 1 from public.social_workout_sessions s where s.creator_id=new.creator_id
   and s.status='active' and (s.invite_payload #>> '{workout,id}')::uuid=source_id)
 then raise exception 'An active shared lobby already exists' using errcode='23505'; end if;
 return new;
end;
$$;
revoke all on function private.guard_duplicate_approved_shared_lobby() from public,anon,authenticated;
create trigger guard_duplicate_approved_shared_lobby before insert on public.social_workout_sessions
for each row execute function private.guard_duplicate_approved_shared_lobby();
