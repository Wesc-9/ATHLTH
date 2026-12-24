-- Who follows whom is decided here, not in the app.
-- A follow list can be read by its owner, by everyone when the profile is
-- public, and by people who follow each other. Blocked people never see it.
CREATE OR REPLACE FUNCTION private.can_view_follow_list(owner_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  select coalesce(
    (select auth.uid()) = owner_id
    or (
      (select auth.uid()) is not null
      and not private.is_blocked(owner_id)
      and (private.can_follow_public_profile(owner_id) or private.are_friends(owner_id))
    ), false);
$function$;
REVOKE ALL ON FUNCTION private.can_view_follow_list(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_follow_list(uuid) TO authenticated;

-- Both people must allow it, so a closed profile is not revealed through
-- somebody else's list. Your own follows are always yours to read.
DROP POLICY IF EXISTS "authenticated users can read follows" ON public.profile_follows;
DROP POLICY IF EXISTS "follows visible to both people and permitted visitors" ON public.profile_follows;
CREATE POLICY "follows visible to both people and permitted visitors"
  ON public.profile_follows FOR SELECT TO authenticated
  USING (
    (select auth.uid()) IN (follower_id, following_id)
    OR (private.can_view_follow_list(follower_id) AND private.can_view_follow_list(following_id))
  );

-- One answer for the profile page. Counts are real; closed profiles are
-- counted but never named.
CREATE OR REPLACE FUNCTION private.athlth_follow_overview(target_user_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  select case when not private.can_view_follow_list(target_user_id) then
    jsonb_build_object('can_open', false, 'follower_count', 0, 'following_count', 0,
                       'followers', '[]'::jsonb, 'following', '[]'::jsonb)
  else (
    with people as (
      select f.follower_id as person, true as is_follower from public.profile_follows f where f.following_id = target_user_id
      union all
      select f.following_id, false from public.profile_follows f where f.follower_id = target_user_id
    ), shown as (
      select p.person, p.is_follower, private.can_view_follow_list(p.person) as named
      from people p where not private.is_blocked(p.person)
    )
    select jsonb_build_object(
      'can_open', true,
      'follower_count', count(*) filter (where is_follower),
      'following_count', count(*) filter (where not is_follower),
      'followers', coalesce(jsonb_agg(person) filter (where is_follower and named), '[]'::jsonb),
      'following', coalesce(jsonb_agg(person) filter (where not is_follower and named), '[]'::jsonb))
    from shown
  ) end;
$function$;
REVOKE ALL ON FUNCTION private.athlth_follow_overview(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.athlth_follow_overview(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.athlth_follow_overview(target_user_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path TO ''
AS $wrapper$
  select private.athlth_follow_overview(target_user_id);
$wrapper$;
REVOKE ALL ON FUNCTION public.athlth_follow_overview(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.athlth_follow_overview(uuid) TO authenticated;
