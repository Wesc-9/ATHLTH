CREATE OR REPLACE FUNCTION public.create_planned_group_workout_lobby(p_source uuid, p_payload jsonb, p_creator_name text, p_creator_username text, p_friends jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 actor uuid := auth.uid();
 guests uuid[];
 existing_guests uuid[];
 existing_room public.social_workout_sessions%rowtype;
 snapshot jsonb;
 payload jsonb;
begin
 if actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
 if p_source is null or jsonb_typeof(p_friends) is distinct from 'array'
    or jsonb_array_length(p_friends) not between 2 and 5
    or jsonb_typeof(p_payload->'workout') is distinct from 'object'
 then raise exception 'Invalid planned group invitation' using errcode='22023'; end if;
 select array_agg(distinct (v->>'id')::uuid order by (v->>'id')::uuid) into guests
 from jsonb_array_elements(p_friends) v;
 if cardinality(guests) <> jsonb_array_length(p_friends) or actor=any(guests)
    or array_position(guests,null) is not null
 then raise exception 'Invalid group membership' using errcode='22023'; end if;
 if exists(select 1 from unnest(guests) g(id)
           where not private.are_friends(g.id) or private.is_blocked(g.id))
 then raise exception 'All invitees must be mutual unblocked friends' using errcode='42501'; end if;
 snapshot := (p_payload->'workout') - array['gearIDs','spotifyPlaylist','spotifyAutoplayOnStart',
    'spotifyIntervalTrack','targetPaceSecondsPerKilometer','ghostTargetDurationSeconds','ghostUpdates',
    'lobbyRouteFreeGhostEnabled','sharedSourceOwnerID','sharedSourceSessionID','invitedPartnerID'];
 if (snapshot->>'id')::uuid is distinct from p_source
    or (snapshot->>'plannedGroupLobbyID')::uuid is distinct from p_source
    or snapshot->>'scheduledStart' is null
    or nullif(btrim(snapshot->>'title'),'') is null or snapshot->>'kind' is null
    or p_payload->>'participationMode' not in ('physical','remote')
    or p_payload->>'participationMode' is null
 then raise exception 'Invalid group workout snapshot' using errcode='22023'; end if;
 snapshot := snapshot || jsonb_build_object('allowInviteeExercises',coalesce((snapshot->>'allowInviteeExercises')::boolean,false));
 payload := p_payload || jsonb_build_object('workout',snapshot,
   'maxParticipants',cardinality(guests)+1,'startIndependently',false,'groupRecipeRevision',0);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_source::text,73951));
 select * into existing_room from public.social_workout_sessions where id=p_source;
 if found then
   select array_agg(user_id order by user_id) into existing_guests
   from public.social_workout_participants where session_id=p_source and user_id<>actor;
   if existing_room.creator_id is distinct from actor or existing_room.status<>'active'
      or existing_room.coordinated_start_at is not null
      or (existing_room.invite_payload #>> '{workout,plannedGroupLobbyID}')::uuid is distinct from p_source
      or existing_guests is distinct from guests
      or (existing_room.invite_payload-'createdAt') is distinct from (payload-'createdAt')
   then raise exception 'Group lobby already exists with another recipe or membership' using errcode='23505'; end if;
   return p_source;
 end if;
 if exists(select 1 from public.social_workout_draft_lobbies d where d.source_workout_id=p_source)
 then raise exception 'A two-person draft already exists' using errcode='23505'; end if;
 insert into public.social_workout_sessions(id,creator_id,title,workout_kind,status,started_at,invite_payload,workout_phase)
 values(p_source,actor,snapshot->>'title',snapshot->>'kind','active',now(),payload,'planned');
 insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot,username_snapshot,responded_at)
 values(p_source,actor,actor,'creator',left(coalesce(nullif(p_creator_name,''),'Athlete'),100),left(p_creator_username,100),now());
 insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot,username_snapshot)
 select p_source,(v->>'id')::uuid,actor,'invited',left(coalesce(nullif(v->>'name',''),'Athlete'),100),left(v->>'username',100)
 from jsonb_array_elements(p_friends) v;
 return p_source;
end;
$function$
;
alter table public.social_workout_participants add column group_ready_recipe_revision integer;

-- Only accepted group members may author a new exercise revision. The
-- owner controls edit mode; time, route, membership and private data stay fixed.
create function private.save_planned_group_recipe(p_session uuid,p_revision integer,p_workout jsonb)
returns integer language plpgsql security definer set search_path='' as $$
declare
 actor uuid := auth.uid();
 room public.social_workout_sessions%rowtype;
 old_recipe jsonb;
 new_recipe jsonb;
 rev integer;
 fields text[] := array['title','kind','durationMinutes','targetDistanceKilometers','workoutCategory',
 'workoutBlocks','exercises','runningWorkout','runningWorkouts','audioCoachConfiguration'];
begin
 if actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
 select * into room from public.social_workout_sessions where id=p_session for update;
 if not found or room.status<>'active' or room.workout_phase<>'planned' or room.coordinated_start_at is not null
 or room.invite_payload #>> '{workout,plannedGroupLobbyID}' is distinct from p_session::text
 or room.invite_payload #>> '{workout,allowInviteeExercises}' is distinct from 'true'
 or not exists(select 1 from public.social_workout_participants where session_id=p_session and user_id=actor and state in ('creator','accepted'))
 or (actor<>room.creator_id and (not private.are_friends(room.creator_id) or private.is_blocked(room.creator_id)))
 then raise exception 'Group editing is not available' using errcode='42501'; end if;
 rev := coalesce((room.invite_payload->>'groupRecipeRevision')::integer,0);
 if p_revision is distinct from rev then raise exception 'The group workout has changed. Reload before saving.' using errcode='40001'; end if;
 -- A ready athlete has agreed to a specific recipe. They must undo Ready
 -- before anyone can replace that recipe.
 perform 1 from public.social_workout_participants where session_id=p_session for share;
 if exists(select 1 from public.social_workout_participants where session_id=p_session
 and state<>'declined' and (ready_at is not null or workout_started_at is not null))
 then raise exception 'All participants must undo Ready before editing' using errcode='55000'; end if;
 old_recipe := room.invite_payload->'workout';
 if jsonb_typeof(p_workout) is distinct from 'object' or p_workout->>'id' is distinct from p_session::text
 or nullif(btrim(p_workout->>'title'),'') is null or length(p_workout->>'title')>200
 or p_workout->>'kind' is null or octet_length(p_workout::text)>500000
 or p_workout->>'routeID' is distinct from old_recipe->>'routeID'
 then raise exception 'Invalid group recipe or changed route' using errcode='22023'; end if;
 select (old_recipe-fields) || coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into new_recipe
 from jsonb_each(p_workout) where key=any(fields);
 update public.social_workout_sessions set invite_payload=room.invite_payload ||
 jsonb_build_object('workout',new_recipe,'groupRecipeRevision',rev+1),
 title=new_recipe->>'title',workout_kind=new_recipe->>'kind',updated_at=now()
 where id=p_session;
 return rev+1;
end $$;
revoke all on function private.save_planned_group_recipe(uuid,integer,jsonb) from public,anon,authenticated;
grant execute on function private.save_planned_group_recipe(uuid,integer,jsonb) to authenticated;
create function public.save_planned_group_recipe(p_session uuid,p_revision integer,p_workout jsonb)
returns integer language sql security invoker set search_path='' as $$
 select private.save_planned_group_recipe(p_session,p_revision,p_workout);
$$;
revoke all on function public.save_planned_group_recipe(uuid,integer,jsonb) from public,anon,authenticated;
grant execute on function public.save_planned_group_recipe(uuid,integer,jsonb) to authenticated;

-- Serialize ready acknowledgement and edits on the session row. An old
-- client cannot mark a changed recipe ready without its revision number.
create function private.guard_group_ready_recipe() returns trigger
language plpgsql security definer set search_path='' as $$
declare room public.social_workout_sessions%rowtype;
begin
 if new.ready_at is null or (new.ready_at is not distinct from old.ready_at
 and new.group_ready_recipe_revision is not distinct from old.group_ready_recipe_revision) then return new; end if;
 select * into room from public.social_workout_sessions where id=new.session_id for share;
 if room.invite_payload #>> '{workout,plannedGroupLobbyID}' is not null
 and coalesce(new.group_ready_recipe_revision,0)<>coalesce((room.invite_payload->>'groupRecipeRevision')::integer,0)
 then raise exception 'Review the latest group recipe before pressing Ready' using errcode='40001'; end if;
 return new;
end $$;
revoke all on function private.guard_group_ready_recipe() from public,anon,authenticated;
create trigger guard_group_ready_recipe before update of ready_at,group_ready_recipe_revision
on public.social_workout_participants for each row execute function private.guard_group_ready_recipe();

create function public.set_planned_group_ready(p_session uuid,p_revision integer,p_device text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare room public.social_workout_sessions%rowtype;
begin
 select * into room from public.social_workout_sessions where id=p_session;
 if not found or auth.uid() is null or room.status<>'active'
 or room.invite_payload #>> '{workout,plannedGroupLobbyID}' is null
 or p_revision is distinct from coalesce((room.invite_payload->>'groupRecipeRevision')::integer,0)
 or p_device not in ('iphone','apple_watch') then
 raise exception 'Review the latest group recipe before pressing Ready' using errcode='40001'; end if;
 update public.social_workout_participants set ready_at=now(),capture_device=p_device,group_ready_recipe_revision=p_revision
 where session_id=p_session and user_id=auth.uid() and state in ('creator','accepted') and workout_started_at is null;
 return found;
end $$;
revoke all on function public.set_planned_group_ready(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.set_planned_group_ready(uuid,integer,text) to authenticated;

