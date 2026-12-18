-- REVIEW CANDIDATE ONLY; not an applied migration.
-- Verified against the live policy definitions on 2026-12-18.
-- Before deploying, generate a migration with `supabase migration new`,
-- test the owner/mutual/one-way/stranger/blocked matrix on a disposable DB,
-- and obtain authorization for deployment. No data rewrite is required.

-- Preserve the owner exception. The global audience is a ceiling, not just
-- an app-side display preference. Include the missing training-focus case.
CREATE OR REPLACE FUNCTION private.can_view_social_section(owner_id uuid, section_name text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT coalesce((SELECT auth.uid()) = owner_id, false)
    OR (
      (SELECT auth.uid()) IS NOT NULL
      AND private.can_view_social_profile(owner_id)
      AND EXISTS (
        SELECT 1
        FROM public.profile_social_settings s
        CROSS JOIN LATERAL (SELECT CASE section_name
          WHEN 'training_focus' THEN s.training_focus_visibility
          WHEN 'presence' THEN CASE WHEN s.share_training_presence THEN s.training_presence_visibility END
          WHEN 'performance' THEN CASE WHEN s.share_performance_stats THEN s.performance_stats_visibility END
          WHEN 'workout_totals' THEN CASE WHEN s.share_workout_totals THEN s.performance_stats_visibility END
          WHEN 'trophies' THEN CASE WHEN s.share_trophy_cabinet THEN s.trophy_cabinet_visibility END
          WHEN 'activity' THEN CASE WHEN s.share_recent_activity THEN s.recent_activity_visibility END
          WHEN 'goals' THEN 'private'
          WHEN 'gear' THEN CASE WHEN s.share_gear THEN s.gear_visibility END
          WHEN 'running_prs' THEN CASE WHEN s.share_running_prs THEN s.running_prs_visibility END
          WHEN 'strength_prs' THEN CASE WHEN s.share_strength_prs THEN s.strength_prs_visibility END
          ELSE 'private'
        END AS audience) a
        WHERE s.user_id = owner_id
          AND (a.audience = 'public' OR (a.audience = 'friends' AND private.are_friends(owner_id)))
      )
    );
$function$;
REVOKE ALL ON FUNCTION private.can_view_social_section(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_view_social_section(uuid,text) TO authenticated;

-- The gear editor uses is_featured for its "Show on profile" switch. Private
-- equipment notes, sizes, usage targets etc. are not part of the public card.
DROP POLICY IF EXISTS "profile gear select allowed" ON public.profile_gear;
CREATE POLICY "profile gear select allowed" ON public.profile_gear
FOR SELECT TO authenticated USING (
  user_id = (SELECT auth.uid()) OR (is_featured AND private.can_view_social_section(user_id, 'gear'))
);
DROP POLICY IF EXISTS "profile gear details select allowed" ON public.profile_gear_details;
CREATE POLICY "profile gear details select allowed" ON public.profile_gear_details
FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));

-- Pet visibility is constrained by the overall profile audience and blocks.
DROP POLICY IF EXISTS "pet_owner_or_shared_read" ON public.profile_pets;
CREATE POLICY "pet_owner_or_shared_read" ON public.profile_pets
FOR SELECT TO authenticated USING (
  user_id = (SELECT auth.uid()) OR (is_public AND show_on_profile AND private.can_view_social_profile(user_id))
);

-- All personal goals remain private, including legacy social rows and posts.
DROP POLICY IF EXISTS "social profile goals select allowed" ON public.social_profile_goals;
CREATE POLICY "social profile goals select allowed" ON public.social_profile_goals
FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
-- Prevent legacy clients from publishing new social goal records.
CREATE POLICY "social goals private only insert" ON public.social_profile_goals
AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (false);
CREATE POLICY "social goals private only update" ON public.social_profile_goals
AS RESTRICTIVE FOR UPDATE TO authenticated USING (false) WITH CHECK (false);
CREATE POLICY "social activities no goal insert" ON public.social_activities
AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (kind <> 'goal' AND NOT (kind = 'trophy' AND (lower(coalesce(metadata->>'trophy_id','')) LIKE 'goal.%' OR lower(coalesce(event_key,'')) LIKE 'trophy-goal.%')));
CREATE POLICY "social activities no goal update" ON public.social_activities
AS RESTRICTIVE FOR UPDATE TO authenticated WITH CHECK (kind <> 'goal' AND NOT (kind = 'trophy' AND (lower(coalesce(metadata->>'trophy_id','')) LIKE 'goal.%' OR lower(coalesce(event_key,'')) LIKE 'trophy-goal.%')));
CREATE POLICY "social activities goal owner only" ON public.social_activities
AS RESTRICTIVE FOR SELECT TO authenticated USING (actor_id = (SELECT auth.uid()) OR (kind <> 'goal' AND NOT (kind = 'trophy' AND (lower(coalesce(metadata->>'trophy_id','')) LIKE 'goal.%' OR lower(coalesce(event_key,'')) LIKE 'trophy-goal.%'))));

-- Legacy goal-based trophy awards can contain the private goal title.
-- A mixed legacy showcase is hidden until a new client publishes a clean
-- snapshot. The owner's own trophy history remains untouched.
CREATE POLICY "social trophy showcase excludes private goals"
ON public.social_trophy_showcases AS RESTRICTIVE FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()) OR NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(items) AS award(item)
  WHERE lower(coalesce(award.item->>'trophy_id', '')) LIKE 'goal.%'
     OR lower(coalesce(award.item->>'category', '')) IN ('goals', 'mål')
));

-- The combined source row contains independently consented columns. Owners
-- retain direct read/write; other viewers can only use the redacted RPC.
CREATE POLICY "social performance owner direct read"
ON public.social_performance_stats AS RESTRICTIVE FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()));

CREATE OR REPLACE FUNCTION public.read_shared_profile_performance(target_user_id uuid)
RETURNS TABLE (
  user_id uuid,
  fastest_1k_seconds double precision, fastest_1k_date timestamptz,
  fastest_5k_seconds double precision, fastest_5k_date timestamptz,
  fastest_marathon_seconds double precision, fastest_marathon_date timestamptz,
  longest_workout_seconds double precision, longest_workout_date timestamptz, longest_workout_activity text,
  longest_distance_meters double precision, longest_distance_date timestamptz, longest_distance_activity text,
  longest_run_meters double precision, longest_run_date timestamptz,
  total_workout_count integer, total_training_seconds double precision,
  total_running_distance_meters double precision, updated_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT p.user_id,
    CASE WHEN consent.running THEN p.fastest_1k_seconds END,
    CASE WHEN consent.running THEN p.fastest_1k_date END,
    CASE WHEN consent.running THEN p.fastest_5k_seconds END,
    CASE WHEN consent.running THEN p.fastest_5k_date END,
    CASE WHEN consent.running THEN p.fastest_marathon_seconds END,
    CASE WHEN consent.running THEN p.fastest_marathon_date END,
    CASE WHEN consent.performance THEN p.longest_workout_seconds END,
    CASE WHEN consent.performance THEN p.longest_workout_date END,
    CASE WHEN consent.performance THEN p.longest_workout_activity END,
    CASE WHEN consent.performance THEN p.longest_distance_meters END,
    CASE WHEN consent.performance THEN p.longest_distance_date END,
    CASE WHEN consent.performance THEN p.longest_distance_activity END,
    CASE WHEN consent.running THEN p.longest_run_meters END,
    CASE WHEN consent.running THEN p.longest_run_date END,
    CASE WHEN consent.totals THEN p.total_workout_count END,
    CASE WHEN consent.totals THEN p.total_training_seconds END,
    CASE WHEN consent.totals THEN p.total_running_distance_meters END,
    p.updated_at
  FROM public.social_performance_stats p
  CROSS JOIN LATERAL (
    SELECT private.can_view_social_section(target_user_id, 'running_prs') AS running,
           private.can_view_social_section(target_user_id, 'performance') AS performance,
           private.can_view_social_section(target_user_id, 'workout_totals') AS totals
  ) consent
  WHERE p.user_id = target_user_id AND (SELECT auth.uid()) IS NOT NULL
    AND (consent.running OR consent.performance OR consent.totals);
$function$;
REVOKE ALL ON FUNCTION public.read_shared_profile_performance(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.read_shared_profile_performance(uuid) TO authenticated;

-- Partner discovery: public opted-in directory and public training focus only.
-- Similarity is limited to an explicitly public 5K record on both profiles.
CREATE OR REPLACE FUNCTION public.find_shared_training_partners(p_focus text, p_similar_5k boolean DEFAULT false)
RETURNS TABLE(user_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT s.user_id
  FROM public.profile_social_settings s
  JOIN public.social_training_focus f ON f.user_id = s.user_id
  WHERE (SELECT auth.uid()) IS NOT NULL AND s.user_id <> (SELECT auth.uid())
    AND s.discoverable AND s.profile_visibility = 'public'
    AND s.training_focus_visibility = 'public'
    AND p_focus = ANY(f.focuses)
    AND private.can_view_social_section(s.user_id, 'training_focus')
    AND (
      NOT p_similar_5k OR (
        p_focus = 'running' AND s.share_running_prs AND s.running_prs_visibility = 'public'
        AND private.can_view_social_section(s.user_id, 'running_prs')
        AND EXISTS (
          SELECT 1 FROM public.profile_social_settings mine
          JOIN public.social_performance_stats own ON own.user_id = mine.user_id
          JOIN public.social_performance_stats other ON other.user_id = s.user_id
          WHERE mine.user_id = (SELECT auth.uid()) AND mine.profile_visibility = 'public'
            AND mine.share_running_prs AND mine.running_prs_visibility = 'public'
            AND own.fastest_5k_seconds BETWEEN 300 AND 18000
            AND other.fastest_5k_seconds BETWEEN 300 AND 18000
            AND other.fastest_5k_seconds BETWEEN own.fastest_5k_seconds * 0.85 AND own.fastest_5k_seconds * 1.15
        )
      )
    )
  ORDER BY s.user_id
  LIMIT 25;
$function$;
REVOKE ALL ON FUNCTION public.find_shared_training_partners(text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.find_shared_training_partners(text, boolean) TO authenticated;

-- Minimal friend viewer; never return coordinates, route, workout title,
-- biometric details, or ids for accessing live session data.
CREATE OR REPLACE FUNCTION public.read_shared_friend_live_training(target_user_id uuid)
RETURNS TABLE(started_at timestamptz, status text, ended_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT l.started_at, l.status, l.ended_at
  FROM public.live_workout_sessions l
  WHERE l.owner_id = target_user_id
    AND private.can_view_training_now(target_user_id)
    AND private.can_view_social_section(target_user_id, 'presence')
    AND private.can_view_live_workout(l.id)
    AND EXISTS (
      SELECT 1 FROM public.profile_social_settings s
      WHERE s.user_id = target_user_id AND s.share_live_workout_location
    )
    AND l.visibility IN ('followers', 'mutuals')
    AND l.status IN ('active', 'paused') AND l.ended_at IS NULL
    AND l.started_at BETWEEN now() - interval '12 hours' AND now()
    AND EXISTS (
      SELECT 1 FROM public.social_presence p
      WHERE p.user_id = target_user_id AND p.state = 'training'
        AND p.updated_at BETWEEN now() - interval '3 minutes' AND now()
    )
  ORDER BY l.started_at DESC
  LIMIT 1;
$function$;
REVOKE ALL ON FUNCTION public.read_shared_friend_live_training(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.read_shared_friend_live_training(uuid) TO authenticated;
