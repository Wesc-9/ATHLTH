-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid();
 boss uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid();
 fixture uuid:=gen_random_uuid(); session_id uuid:=gen_random_uuid();
 lobby jsonb; mine jsonb; theirs jsonb; n integer; exercise uuid;
begin
 if has_function_privilege('anon','public.arena_club_match_lobby(uuid)','execute')
 or has_table_privilege('authenticated','public.arena_club_match_coaches','select')
 or has_table_privilege('anon','public.community_group_activity_cheers','select')
 then raise exception 'Permission mismatch'; end if;

 perform set_config('request.jwt.claim.sub',boss::text,true);
 insert into auth.users(id) values(boss),(rival),(mate);
 insert into public.profiles(id) values(boss),(rival),(mate) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,boss,'Test Home','Test fixture','Oslo','public','open',false),
       (away,rival,'Test Away','Test fixture','Oslo','public','open',false);
 if (select theme_key from public.community_groups where id=home) is distinct from 'midnight'
 then raise exception 'Default colour mismatch'; end if;
 update public.community_groups set theme_key='yellow' where id=home;
 update public.community_groups set theme_key='graphite' where id=home;

 insert into public.community_group_members(group_id,user_id,role) values(home,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(home,mate,'member');

 insert into public.community_group_events(id,group_id,creator_id,title,starts_at,meeting_name)
 values(session_id,home,boss,'Test session',now()+interval '1 day','Test place');
 insert into public.community_group_event_rsvps(group_id,event_id,user_id,status)
 values(home,session_id,mate,'going')
 on conflict(event_id,user_id) do update set status='going';
 update public.community_group_event_rsvps set status='maybe' where event_id=session_id and user_id=mate;
 update public.community_group_event_rsvps set status='going' where event_id=session_id and user_id=mate;
 select count(*) into n from public.community_group_activity where group_id=home and kind='event_joined' and actor_id=mate;
 if n<>1 then raise exception 'RSVP should be logged once, got %', n; end if;

 select e.id into strict exercise from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category in ('strength','core','strength-endurance','carry','conditioning') order by e.id limit 1;
 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
  format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,
  registration_deadline,lineup_deadline,schedule_state,exercise_id)
 values(fixture,home,away,'Test Home','Test Away','Fixture','team',now()+interval '7 days',now()+interval '8 days',
  'pending',boss,3,'handicap',2,'total','repetitions',now()+interval '3 days',now()+interval '5 days','registration',exercise);
 update public.arena_club_match_proposals set status='accepted' where id=fixture;

 select count(*) into n from public.social_inbox_events where entity_type='arena_club_match' and entity_id=fixture;
 if n<>3 then raise exception 'Every member should be told once, got %', n; end if;
 select count(*) into n from public.community_group_activity where kind='match_accepted' and entity_id=fixture;
 if n<>2 then raise exception 'Both clubs should log the match, got %', n; end if;

 insert into public.arena_club_match_availability(match_id,club_id,user_id) values(fixture,home,mate);
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot) values(fixture,home,boss,1),(fixture,away,rival,1);
 perform public.arena_set_match_coach(fixture,home,mate);

 lobby:=public.arena_club_match_lobby(fixture);
 mine:=lobby->'teams'->0; theirs:=lobby->'teams'->1;
 if (mine->>'ready_count')::int<>1 or jsonb_array_length(mine->'ready')<>1
 or jsonb_array_length(mine->'lineup')<>1 or mine->'coach'->>'user_id' is distinct from mate::text
 then raise exception 'Own team mismatch: %', mine; end if;
 if jsonb_array_length(theirs->'ready')<>0 or jsonb_array_length(theirs->'lineup')<>1
 or (theirs->>'own')::boolean or (theirs->>'can_set_coach')::boolean
 then raise exception 'Opponent team mismatch: %', theirs; end if;

 begin
  perform public.arena_set_match_coach(fixture,away,rival);
  raise exception 'Coach permission missing';
 exception when raise_exception then
  if sqlerrm <> 'Only club managers can choose the coach' then raise; end if;
 end;

 perform public.record_community_group_workout_details(gen_random_uuid(),now(),'running',12000,3600,null);
 select count(*) into n from public.get_community_group_records(home);
 if n<>0 then raise exception 'Records must be opt-in'; end if;
 perform public.set_community_group_record_sharing(home,true);
 select count(*) into n from public.get_community_group_records(home);
 if n<>2 then raise exception 'Expected run and session records, got %', n; end if;
 if not exists(select 1 from public.get_community_group_monthly_top(home) t where t.user_id=boss and t.workout_count=1)
 then raise exception 'Monthly top mismatch'; end if;

 update public.arena_club_match_proposals set schedule_state='completed' where id=fixture;
 select count(*) into n from public.community_group_activity where kind='match_result' and entity_id=fixture;
 if n<>2 then raise exception 'Both clubs should log the result, got %', n; end if;

 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 begin
  perform public.arena_club_match_lobby(fixture);
  raise exception 'Outsider saw the lobby';
 exception when raise_exception then
  if sqlerrm <> 'Club membership required' then raise; end if;
 end;
end $test$;
rollback;
