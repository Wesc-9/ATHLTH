-- Validate the exact publication contract before any future release of
-- custom measurement rules. This helper performs no writes, and is private.
create or replace function private.athlth_manual_strength_publication_valid(p_setup jsonb)
returns boolean language plpgsql stable set search_path='' as $$
declare rules jsonb:=p_setup->'raceRules'; selected jsonb:=p_setup->'selectedExerciseIDs';
 items jsonb:=rules->'measureDrafts'; item jsonb; exercise uuid; seen uuid[]:=array[]::uuid[];
begin
 if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 12
    or jsonb_typeof(selected) is distinct from 'array' or jsonb_array_length(selected) not between 1 and 12
    or (select count(distinct lower(x.id)) from jsonb_array_elements_text(selected) x(id))<>jsonb_array_length(selected)
    or rules->>'exerciseScoringVersion' is distinct from '2'
    or rules->>'discipline' is distinct from 'workout'
    or coalesce(rules->>'scoringMode','ranking') not in ('ranking','winner','completion')
    or coalesce(rules->>'recordingDevice','any')<>'any'
    or coalesce(p_setup->>'singleEventMode','false')<>'true' then return false; end if;
 for item in select value from jsonb_array_elements(items) loop
   if jsonb_typeof(item) is distinct from 'object' or item->>'activity' is distinct from 'strength'
      or private.athlth_manual_strength_metric(item->>'measure') is null
      or nullif(item->>'routeID','') is not null
      or coalesce(length(item->>'executionRules'),0)>500
      or coalesce(length(item->>'libraryName'),0) not between 1 and 240
      or coalesce((item->>'attempts')::integer,0) not between 1 and 10
      or coalesce((item->>'pointsWeight')::integer,0) not between 1 and 5
      or coalesce((item->>'repetitions')::integer,0) not between 1 and 1000
      or coalesce((item->>'kilograms')::numeric,0) not between 0.1 and 1000
      or coalesce((item->>'durationSeconds')::integer,0) not between 1 and 86400
      or coalesce(item->>'loadMode','individual') not in ('individual','shared','bodyweight')
      or coalesce(item->>'loadBasis','totalKilograms') not in ('totalKilograms','kilogramsPerHand','machineStackKilograms')
      then return false; end if;
   exercise:=(item->>'libraryID')::uuid;
   if exercise is null or exercise=any(seen)
      or not exists(select 1 from jsonb_array_elements_text(selected) x(id) where x.id::uuid=exercise)
      or not exists(select 1 from public.exercise_catalog e where e.id=exercise and e.is_published
         and e.category in ('strength','core','strength-endurance','carry','conditioning'))
      or (rules->'exerciseWeights'->>exercise::text)::integer is distinct from (item->>'pointsWeight')::integer
      then return false; end if;
   seen:=array_append(seen,exercise);
 end loop;
 return true;
exception when invalid_text_representation or numeric_value_out_of_range or invalid_parameter_value then return false;
end;
$$;
revoke all on function private.athlth_manual_strength_publication_valid(jsonb) from public,anon,authenticated;
