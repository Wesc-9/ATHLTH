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
 or p_workout->>'kind' is null or p_workout->>'kind' not in ('running','walking','strength','mobility','recovery','custom')
 or jsonb_typeof(p_workout->'exercises') is distinct from 'array'
 or (p_workout?'workoutBlocks' and jsonb_typeof(p_workout->'workoutBlocks') not in ('array','null'))
 or octet_length(p_workout::text)>500000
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
-- Authenticated callers cannot bypass revision checks using a direct table
-- update. The reviewed private RPC runs under its privileged owner.
create function private.guard_planned_group_recipe_update() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if old.invite_payload #>> '{workout,plannedGroupLobbyID}' is not null
 and current_user in ('authenticated','anon')
 and (new.invite_payload->'workout' is distinct from old.invite_payload->'workout'
 or coalesce(new.invite_payload->>'groupRecipeRevision','0') is distinct from coalesce(old.invite_payload->>'groupRecipeRevision','0'))
 then raise exception 'Use the versioned group recipe endpoint' using errcode='42501'; end if;
 return new;
end $$;
revoke all on function private.guard_planned_group_recipe_update() from public,anon,authenticated;
create trigger guard_planned_group_recipe_update before update of invite_payload on public.social_workout_sessions
for each row execute function private.guard_planned_group_recipe_update();

