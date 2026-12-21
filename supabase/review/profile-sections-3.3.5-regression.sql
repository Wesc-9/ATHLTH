-- Rollback-only integration regression for ATHLTH Developer. Requires a mutual
-- pair and an unrelated account without pending requests or conversations.
-- NEVER remove the deliberate ZX001 subtransaction rollback. No fixture IDs or
-- personal values are returned. Run with administrative SQL access only.
DO $test$
DECLARE
  owner_id uuid;
  friend_id uuid;
  stranger_id uuid;
  result jsonb;
  section text;
  passed integer := 0;
BEGIN
  -- Use live identities only within a rollback-only fixture. No user IDs or data returned.
  SELECT a.user_id,b.user_id INTO owner_id,friend_id FROM public.profile_social_settings a
    JOIN public.profile_social_settings b ON a.user_id<>b.user_id
    WHERE EXISTS (SELECT 1 FROM public.profile_follows f WHERE f.follower_id=a.user_id AND f.following_id=b.user_id)
    AND EXISTS (SELECT 1 FROM public.profile_follows f WHERE f.follower_id=b.user_id AND f.following_id=a.user_id)
    LIMIT 1;
  SELECT s.user_id INTO stranger_id FROM public.profile_social_settings s
    WHERE s.user_id<>owner_id AND s.user_id<>friend_id
    AND NOT EXISTS (SELECT 1 FROM public.profile_follows f WHERE (f.follower_id=s.user_id AND f.following_id=owner_id)
      OR (f.follower_id=owner_id AND f.following_id=s.user_id))
    AND NOT EXISTS (SELECT 1 FROM public.user_blocks b WHERE (b.blocker_id=s.user_id AND b.blocked_id=owner_id)
      OR (b.blocker_id=owner_id AND b.blocked_id=s.user_id))
    AND NOT EXISTS (SELECT 1 FROM public.direct_conversations d WHERE (d.user_a=s.user_id AND d.user_b=owner_id) OR (d.user_a=owner_id AND d.user_b=s.user_id))
    AND NOT EXISTS (SELECT 1 FROM public.friend_requests f WHERE (f.sender_id=s.user_id AND f.recipient_id=owner_id) OR (f.sender_id=owner_id AND f.recipient_id=s.user_id))
    LIMIT 1;
  IF owner_id IS NULL OR friend_id IS NULL OR stranger_id IS NULL THEN RAISE EXCEPTION 'No isolated relationship fixtures available'; END IF;
  BEGIN
    PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated')::text,true);
    UPDATE public.profile_social_settings SET profile_visibility='public',share_gear=true,gear_visibility='friends',
      share_recent_activity=true,recent_activity_visibility='friends',share_trophy_cabinet=true,trophy_cabinet_visibility='friends',
      share_running_prs=true,running_prs_visibility='friends' WHERE user_id=owner_id;
    INSERT INTO public.athlth_profile_record_values(user_id,record_key,display_value,supporting_detail)
      VALUES(owner_id,'profile-summary.v1','{"running":5,"walking":2,"privateRoute":999}','{"running":600,"walking":120,"recovery":99}'),
      (owner_id,'fastest1K','4:06','private test metadata')
      ON CONFLICT (user_id,record_key) DO UPDATE SET display_value=excluded.display_value,supporting_detail=excluded.supporting_detail;
    INSERT INTO public.athlth_profile_record_selection(user_id,selected_kinds)
      VALUES(owner_id,ARRAY['record:fastest1K','award:goal.private'])
      ON CONFLICT (user_id) DO UPDATE SET selected_kinds=excluded.selected_kinds;
    FOREACH section IN ARRAY ARRAY['achievements','gear','competitions','trainingProfile','mostTrained','clubs','workouts','photos'] LOOP
      INSERT INTO public.athlth_profile_record_values(user_id,record_key,display_value)
       VALUES(owner_id,'profile-share.v1.'||section,'visible') ON CONFLICT (user_id,record_key) DO UPDATE SET display_value='visible';
    END LOOP;
    result := public.athlth_read_profile_sections(owner_id);
    IF jsonb_array_length(result->'allowed')<>8 THEN RAISE EXCEPTION 'Owner defaults failed'; END IF;
    passed := passed+1;

    PERFORM set_config('request.jwt.claim.sub',friend_id::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',friend_id,'role','authenticated')::text,true);
    result := public.athlth_read_profile_sections(owner_id);
    IF jsonb_array_length(result->'allowed')<>8 OR result->'counts' <> '{"running":5,"walking":2}'::jsonb
       OR result->'durations'<>'{"running":600,"walking":120}'::jsonb
       OR result->'records'<>'{"fastest1K":"4:06"}'::jsonb
       OR result->'selection'<>'["record:fastest1K"]'::jsonb THEN RAISE EXCEPTION 'Mutual projection or allowlist failed'; END IF;
    passed := passed+1;
    FOREACH section IN ARRAY ARRAY['achievements','gear','competitions','trainingProfile','mostTrained','clubs','workouts','photos'] LOOP
      UPDATE public.athlth_profile_record_values SET display_value='hidden' WHERE user_id=owner_id AND record_key='profile-share.v1.'||section;
      result := public.athlth_read_profile_sections(owner_id);
      IF (result->'allowed') ? section OR (section='trainingProfile' AND result->'durations'<>'{}'::jsonb)
      OR (section='mostTrained' AND result->'counts'<>'{}'::jsonb)
      OR (section='achievements' AND (result->'records'<>'{}'::jsonb OR result->'selection'<>'[]'::jsonb))
      THEN RAISE EXCEPTION 'Hidden section leaked: %',section; END IF;
      UPDATE public.athlth_profile_record_values SET display_value='visible' WHERE user_id=owner_id AND record_key='profile-share.v1.'||section;
      passed := passed+1;
    END LOOP;
    UPDATE public.profile_social_settings SET share_running_prs=false WHERE user_id=owner_id;
    result := public.athlth_read_profile_sections(owner_id);
    IF result->'records'<>'{}'::jsonb OR result->'selection'<>'["showcase:empty"]'::jsonb
      THEN RAISE EXCEPTION 'Legacy privacy boolean ignored'; END IF;
    passed := passed+1;

    PERFORM set_config('request.jwt.claim.sub',stranger_id::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',stranger_id,'role','authenticated')::text,true);
    result := public.athlth_read_profile_sections(owner_id);
    IF result->'allowed'<>'["mostTrained"]'::jsonb OR result->'durations'<>'{}'::jsonb OR result->'records'<>'{}'::jsonb
      OR result->'counts'<>'{"running":5,"walking":2}'::jsonb THEN RAISE EXCEPTION 'Public projection leaked'; END IF;
    passed := passed+1;
    INSERT INTO public.profile_follows(follower_id,following_id) VALUES(stranger_id,owner_id);
    result := public.athlth_read_profile_sections(owner_id);
    IF result->'allowed'<>'["mostTrained"]'::jsonb THEN RAISE EXCEPTION 'One-way follower obtained friend access'; END IF;
    passed := passed+1;
    DELETE FROM public.profile_follows WHERE follower_id=stranger_id AND following_id=owner_id;
    UPDATE public.profile_social_settings SET profile_visibility='friends' WHERE user_id=owner_id;
    result := public.athlth_read_profile_sections(owner_id);
    IF result->'allowed'<>'[]'::jsonb OR result->'counts'<>'{}'::jsonb THEN RAISE EXCEPTION 'Friends-only profile leaked'; END IF;
    passed := passed+1;
    UPDATE public.profile_social_settings SET profile_visibility='public' WHERE user_id=owner_id;
    INSERT INTO public.user_blocks(blocker_id,blocked_id) VALUES(owner_id,stranger_id);
    result := public.athlth_read_profile_sections(owner_id);
    IF result->'allowed'<>'[]'::jsonb OR result->'counts'<>'{}'::jsonb THEN RAISE EXCEPTION 'Blocked viewer leaked'; END IF;
    passed := passed+1;
    UPDATE public.profile_social_settings SET profile_visibility='private' WHERE user_id=owner_id;
    PERFORM set_config('request.jwt.claim.sub',friend_id::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',friend_id,'role','authenticated')::text,true);
    result := public.athlth_read_profile_sections(owner_id);
    IF result->'allowed'<>'[]'::jsonb THEN RAISE EXCEPTION 'Private profile leaked to friend'; END IF;
    passed := passed+1;
    -- Deliberately roll back every fixture change, including account-sync triggers.
    RAISE EXCEPTION USING ERRCODE='ZX001',MESSAGE='test rollback';
  EXCEPTION WHEN SQLSTATE 'ZX001' THEN
    IF passed<>16 THEN RAISE EXCEPTION 'Unexpected test count: %',passed; END IF;
  END;
END
$test$;
