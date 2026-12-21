-- Profile section projection; uses owner-private storage and existing profile audience.
-- Privileged implementation is in a non-exposed schema; public RPC is an invoker wrapper.
-- Account settings and summary are owner-only rows in athlth_profile_record_values.
-- The RPC returns an allowlisted projection, not the underlying private record table.
-- The overall profile audience and block policy remain the access ceiling.
CREATE OR REPLACE FUNCTION private.athlth_read_profile_sections(target_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  viewer uuid := auth.uid();
  mutual boolean := false;
  allowed text[] := ARRAY[]::text[];
  section text;
  duration_json jsonb := '{}'::jsonb;
  count_json jsonb := '{}'::jsonb;
  selected text[] := ARRAY[]::text[];
  visible_selection text[] := ARRAY[]::text[];
  records_json jsonb := '{}'::jsonb;
  token text;
  key text;
  value text;
  category text;
  candidate jsonb;
  raw_counts text;
  raw_durations text;
  settings public.profile_social_settings%ROWTYPE;
  trophy_allowed boolean := false;
  running_allowed boolean := false;
  strength_allowed boolean := false;
  performance_allowed boolean := false;
BEGIN
  IF viewer IS NULL OR target_user_id IS NULL OR
     NOT coalesce(private.can_view_social_profile(target_user_id), false) THEN
    RETURN jsonb_build_object('allowed', allowed, 'durations', duration_json, 'counts', count_json,
      'selection', visible_selection, 'records', records_json);
  END IF;
  mutual := viewer = target_user_id OR coalesce(private.are_friends(target_user_id), false);
  SELECT * INTO settings FROM public.profile_social_settings WHERE user_id = target_user_id;
  trophy_allowed := viewer = target_user_id OR (coalesce(settings.share_trophy_cabinet, false)
    AND coalesce(private.can_view_social_section(target_user_id, 'trophies'), false));
  running_allowed := viewer = target_user_id OR (coalesce(settings.share_running_prs, false)
    AND coalesce(private.can_view_social_section(target_user_id, 'running_prs'), false));
  strength_allowed := viewer = target_user_id OR (coalesce(settings.share_strength_prs, false)
    AND coalesce(private.can_view_social_section(target_user_id, 'strength_prs'), false));
  performance_allowed := viewer = target_user_id OR (coalesce(settings.share_performance_stats, false)
    AND coalesce(private.can_view_social_section(target_user_id, 'performance'), false));
  FOREACH section IN ARRAY ARRAY['achievements','gear','competitions','trainingProfile','mostTrained','clubs','workouts','photos']
  LOOP
    IF (mutual OR section = 'mostTrained') AND NOT EXISTS (
      SELECT 1 FROM public.athlth_profile_record_values v
      WHERE v.user_id = target_user_id AND v.record_key = 'profile-share.v1.' || section AND v.display_value = 'hidden'
    ) THEN
      -- Keep historical content-specific opt-outs. Published workout posts retain
      -- their own per-post visibility policies rather than publishing raw activity.
      IF viewer = target_user_id OR (
        (section <> 'gear' OR (coalesce(settings.share_gear, false)
          AND coalesce(private.can_view_social_section(target_user_id, 'gear'), false)))
        AND (section <> 'photos' OR (coalesce(settings.share_recent_activity, false)
          AND coalesce(private.can_view_social_section(target_user_id, 'activity'), false)))
      ) THEN allowed := array_append(allowed, section); END IF;
    END IF;
  END LOOP;
  -- Only validated coarse category numbers from the designated summary row.
  SELECT v.display_value, v.supporting_detail INTO raw_counts, raw_durations
    FROM public.athlth_profile_record_values v
    WHERE v.user_id = target_user_id AND v.record_key = 'profile-summary.v1';
  FOREACH category IN ARRAY ARRAY['strength','running','walking','sport','cardio','mobility','other']
  LOOP
    IF 'mostTrained' = ANY(allowed) THEN
      BEGIN
        candidate := raw_counts::jsonb -> category;
        IF jsonb_typeof(candidate) = 'number' AND (candidate #>> '{}') ~ '^[0-9]{1,7}$' THEN
          count_json := count_json || jsonb_build_object(category, candidate);
        END IF;
      EXCEPTION WHEN invalid_text_representation THEN NULL;
      END;
    END IF;
    IF 'trainingProfile' = ANY(allowed) THEN
      BEGIN
        candidate := raw_durations::jsonb -> category;
        IF jsonb_typeof(candidate) = 'number' AND (candidate #>> '{}') ~ '^[0-9]{1,10}$' THEN
          duration_json := duration_json || jsonb_build_object(category, candidate);
        END IF;
      EXCEPTION WHEN invalid_text_representation THEN NULL;
      END;
    END IF;
  END LOOP;
  IF 'achievements' = ANY(allowed) THEN
    SELECT selected_kinds INTO selected FROM public.athlth_profile_record_selection WHERE user_id = target_user_id;
    FOREACH token IN ARRAY coalesce(selected, ARRAY[]::text[])
    LOOP
      IF token = 'showcase:empty' THEN visible_selection := array_append(visible_selection, token);
      ELSIF token LIKE 'award:%' THEN
        -- Trophy details themselves are fetched through their existing privacy policy.
        IF trophy_allowed AND lower(token) NOT LIKE 'award:goal.%' THEN
          visible_selection := array_append(visible_selection, token);
        END IF;
      ELSE
        key := CASE WHEN token LIKE 'record:%' THEN substring(token from 8) ELSE token END;
        -- Explicitly selected, fixed-label records only. Do not return metadata,
        -- custom exercise names, or records with arbitrary values.
        IF (key IN ('fastest400M','fastest800M','fastest1K','fastestMile','fastest3K','fastest5K','fastest10K',
          'fastest15K','fastest10Mile','fastestHalfMarathon','fastestMarathon','longestRun','bestRunningAveragePace',
          'fastestFiveMinutePace','fastestTenMinutePace','longestRunningDuration','mostRunningElevationGain',
          'bestWeeklyRunningDistance','mostRunsInWeek','bestRunningMonth')
          AND running_allowed)
          OR (key IN ('strengthBenchPress','strengthBackSquat','strengthDeadlift','strengthShoulderPress',
          'strengthPullUps','strengthDips','strengthChinUps','strengthFrontSquat','strengthWorkoutCount',
          'longestStrengthWorkout','strengthMostSets','strengthMostReps','strengthMostExercises')
          AND strength_allowed)
          OR (key IN ('longestRide','longestWalkOrHike','bestWalkingAveragePace','longestSwim','longestWorkout',
          'longestHIITWorkout','longestRowingWorkout','longestEllipticalWorkout','longestStairClimbingWorkout',
          'longestYogaWorkout','longestCoreWorkout','mostStepsInWorkout')
          AND performance_allowed) THEN
          SELECT v.display_value INTO value FROM public.athlth_profile_record_values v
            WHERE v.user_id = target_user_id AND v.record_key = key;
          IF value IS NOT NULL AND value ~ '^[0-9][0-9 .,:+/%×–-]*( ?(km|m|kg|lb|min|t|s|h|reps|steg|steps|økter|sets|sett|kcal|/km|sek|timer))?$' THEN
            records_json := records_json || jsonb_build_object(key, value);
            visible_selection := array_append(visible_selection, 'record:' || key);
          END IF;
        END IF;
      END IF;
    END LOOP;
    -- An explicit but wholly restricted selection must not fall back to legacy awards.
    IF (cardinality(coalesce(selected, ARRAY[]::text[])) > 0 OR NOT trophy_allowed) AND cardinality(visible_selection) = 0 THEN
      visible_selection := ARRAY['showcase:empty'];
    END IF;
  END IF;
  RETURN jsonb_build_object('allowed', allowed, 'durations', duration_json, 'counts', count_json,
    'selection', visible_selection, 'records', records_json);
END
$function$;
REVOKE ALL ON FUNCTION private.athlth_read_profile_sections(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.athlth_read_profile_sections(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.athlth_read_profile_sections(target_user_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path TO ''
AS $wrapper$
  SELECT private.athlth_read_profile_sections(target_user_id);
$wrapper$;
REVOKE ALL ON FUNCTION public.athlth_read_profile_sections(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.athlth_read_profile_sections(uuid) TO authenticated;
-- Existing content scopes intentionally remain unchanged; the new cards default to on.
-- Verify owner, mutual, one-way follower, stranger, blocked, private account and
-- each hidden card; no custom titles, routes, recovery values, or raw record rows returned.
