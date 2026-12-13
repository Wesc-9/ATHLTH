CREATE OR REPLACE FUNCTION private.save_planned_group_recipe(p_session uuid, p_revision integer, p_workout jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 or (room.invite_payload #>> '{workout,plannedGroupLobbyID}')::uuid is distinct from p_session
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
 if jsonb_typeof(p_workout) is distinct from 'object' or (p_workout->>'id')::uuid is distinct from p_session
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
end $function$
;
CREATE OR REPLACE FUNCTION private.guard_group_ready_recipe()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare room public.social_workout_sessions%rowtype;
begin
 if new.ready_at is null or (new.ready_at is not distinct from old.ready_at
 and new.group_ready_recipe_revision is not distinct from old.group_ready_recipe_revision) then return new; end if;
 select * into room from public.social_workout_sessions where id=new.session_id;
 if room.invite_payload #>> '{workout,plannedGroupLobbyID}' is null then return new; end if;
 select * into room from public.social_workout_sessions where id=new.session_id for share;
 if room.invite_payload #>> '{workout,plannedGroupLobbyID}' is not null
 and coalesce(new.group_ready_recipe_revision,0)<>coalesce((room.invite_payload->>'groupRecipeRevision')::integer,0)
 then raise exception 'Review the latest group recipe before pressing Ready' using errcode='40001'; end if;
 return new;
end $function$
;
