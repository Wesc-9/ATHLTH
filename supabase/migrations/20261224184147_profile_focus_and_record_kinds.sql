-- 1. The shared training focus had no rule here, so it was always refused.
-- 2. Friends can see the remaining record kinds once their kind is shared.
-- Only these lists change. Audience, block checks, owner and grants stay.
DO $migration$
DECLARE
  definition text;
  updated text;
BEGIN
  definition := pg_get_functiondef('private.can_view_social_section(uuid,text)'::regprocedure);
  IF position($s$when 'training_focus' then$s$ IN definition) = 0 THEN
    updated := replace(definition,
      $s$when 'presence' then s.training_presence_visibility$s$,
      $s$when 'presence' then s.training_presence_visibility when 'training_focus' then s.training_focus_visibility$s$);
    IF updated = definition THEN RAISE EXCEPTION 'can_view_social_section has an unexpected body'; END IF;
    EXECUTE updated;
  END IF;

  definition := pg_get_functiondef('private.athlth_read_profile_sections(uuid)'::regprocedure);
  IF position($s$'strengthHeaviestSet'$s$ IN definition) = 0 THEN
    updated := replace(definition, $s$'strengthMostReps','strengthMostExercises')$s$,
      $s$'strengthMostReps','strengthMostExercises',
          'strengthHeaviestSet','strengthEstimatedOneRM','strengthWorkoutVolume','strengthBestRepPR',
          'strengthLifetimeVolume','strengthBestWeeklyVolume','strengthMostCalories','strengthBestSingleSetVolume',
          'strengthBestExerciseVolume','strengthMostRepsInSet','strengthLongestTimedSet','strengthMostWorkoutsInWeek')$s$);
    IF updated = definition THEN RAISE EXCEPTION 'strength record list not found'; END IF;
    definition := updated;
    updated := replace(definition, $s$'longestCoreWorkout','mostStepsInWorkout')$s$,
      $s$'longestCoreWorkout','mostStepsInWorkout','mostActiveCalories')$s$);
    IF updated = definition THEN RAISE EXCEPTION 'other record list not found'; END IF;
    EXECUTE updated;
  END IF;
END
$migration$;
