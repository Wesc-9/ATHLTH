-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 club uuid:=gen_random_uuid(); boss uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid(); quiet uuid:=gen_random_uuid();
 outsider uuid:=gen_random_uuid(); post uuid:=gen_random_uuid(); made uuid:=gen_random_uuid(); session uuid:=gen_random_uuid(); other uuid;
 plan public.community_club_weekly_plans; started public.community_group_challenges; n integer; due timestamptz; blocked boolean;
begin
 if has_table_privilege('anon','public.community_club_weekly_plans','select')
 or has_table_privilege('authenticated','public.community_club_weekly_plans','insert')
 or has_table_privilege('authenticated','public.community_club_weekly_plans','update')
 or has_function_privilege('authenticated','private.roll_club_weekly_plans()','execute')
 then raise exception 'Permission mismatch'; end if;

 insert into auth.users(id) values(boss),(mate),(quiet),(outsider);
 insert into public.profiles(id) values(boss),(mate),(quiet),(outsider) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(club,boss,'Test Club','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(club,boss,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(club,mate,'member'),(club,quiet,'member');
 insert into public.community_group_notification_preferences(group_id,user_id,mode,posts,challenges)
 values(club,quiet,'all',false,false);

 -- A post reaches everyone except the member who turned posts off.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 insert into public.community_group_announcements(id,group_id,author_id,body) values(post,club,boss,'Ny uke');
 if (select count(*) from public.social_inbox_events where entity_id=post and recipient_id=mate)<>1
 or exists(select 1 from public.social_inbox_events where entity_id=post and recipient_id=quiet)
 then raise exception 'Post choice was not followed'; end if;

 -- An answer reaches the author once, never the person who wrote it.
 insert into public.community_group_content_comments(group_id,content_type,content_id,author_id,body)
 values(club,'announcement',post,mate,'Klar!'),(club,'announcement',post,boss,'Bra');
 select count(*) into n from public.social_inbox_events
 where group_id=club and entity_type='community_group_content_comment' and kind='group_update';
 if n<>1 then raise exception 'Expected one answer notice, got %',n; end if;
 update public.community_group_notification_preferences set muted_until=now()+interval '1 hour' where user_id=boss;
 insert into public.community_group_notification_preferences(group_id,user_id,mode,muted_until)
 values(club,boss,'all',now()+interval '1 hour') on conflict(group_id,user_id) do update set muted_until=excluded.muted_until;
 insert into public.community_group_content_comments(group_id,content_type,content_id,author_id,body)
 values(club,'announcement',post,mate,'Enda et svar');
 if (select count(*) from public.social_inbox_events
     where group_id=club and entity_type='community_group_content_comment' and kind='group_update')<>1
 then raise exception 'A paused Club still sent a notice'; end if;
 -- Old app versions only write mode. It must not undo the choices.
 insert into public.community_group_notification_preferences(group_id,user_id,mode) values(club,quiet,'all')
 on conflict(group_id,user_id) do update set mode=excluded.mode;
 if (select posts from public.community_group_notification_preferences where user_id=quiet) then raise exception 'Choice was lost'; end if;

 -- Only publishers make weekly challenges, with the limits of the week.
 perform public.create_community_group_weekly_challenge_v2(made,club,'Sykkeltoget','','distance_km',120,
  now()-interval '1 minute',now()+interval '3 days',null,'{"activity_type":"cycling"}',null);
 select * into strict started from public.community_group_challenges where id=made;
 if started.challenge_kind<>'weekly' or started.activity_config->>'activity_type'<>'cycling' or started.activity_config->>'mode'<>'free'
 or (select featured_challenge_id from public.community_groups where id=club) is distinct from made
 then raise exception 'Weekly challenge was saved wrong'; end if;
 if (select count(*) from public.social_inbox_events where entity_id=made and recipient_id=mate)<>1
 or exists(select 1 from public.social_inbox_events where entity_id=made and recipient_id=quiet)
 then raise exception 'Challenge choice was not followed'; end if;
 blocked:=false;
 begin perform public.create_community_group_weekly_challenge_v2(gen_random_uuid(),club,'Kilo','','strength_volume_kg',100,
  now(),now()+interval '3 days',null,'{"activity_type":"running"}',null);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Kilos were allowed for running'; end if;
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.save_club_weekly_plan_v1(club,true,1,360,7,true,'Europe/Oslo','[{"title":"A","metric":"workouts","target":4}]');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A member could plan for the Club'; end if;

 -- The app leaves out what is empty: no activity, no picture, no options.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 other:=gen_random_uuid();
 perform public.create_community_group_weekly_challenge_v2(p_id=>other,p_group_id=>club,p_title=>'Fire hver',p_summary=>'',
  p_metric=>'workouts',p_target_value=>4,p_starts_at=>now()+interval '40 days',p_ends_at=>now()+interval '45 days',p_goal_per_member=>true);
 select * into strict started from public.community_group_challenges where id=other;
 if not started.goal_per_member or started.target_value<>4 or started.activity_config is not null
 or (select goal_per_member from public.community_group_challenges where id=made)
 then raise exception 'Goal for each member was saved wrong'; end if;
 delete from public.community_group_challenges where id=other;
 if exists(select 1 from pg_proc where pronamespace='public'::regnamespace and pronargdefaults<2
  and proname in ('create_community_group_challenge_v2','create_community_group_event_v2',
  'update_community_group_challenge_v2','update_community_group_event_v2','create_community_group_weekly_challenge_v1'))
 then raise exception 'An empty activity would not be accepted'; end if;
 if has_function_privilege('anon','public.create_community_group_weekly_challenge_v2(uuid,uuid,text,text,text,double precision,timestamptz,timestamptz,text,jsonb,jsonb,boolean)','execute')
 or has_function_privilege('anon','public.create_community_group_challenge_v2(uuid,uuid,text,text,text,double precision,timestamptz,timestamptz,text,jsonb,jsonb)','execute')
 then raise exception 'Signed-out users can create challenges'; end if;

 -- The plan starts one challenge at a time and takes turns.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 plan:=public.save_club_weekly_plan_v1(club,true,1,360,7,false,'Europe/Oslo',
  '[{"id":"a","title":"Dugnaden","metric":"active_minutes","target":300,"image":"athlth-asset://GoalRunning"},{"id":"b","title":"Løftet","metric":"strength_volume_kg","target":9000,"activity":"strength","each":true}]');
 if plan.next_start_at<=now() or extract(isodow from plan.next_start_at at time zone 'Europe/Oslo')<>1
 or (plan.next_start_at at time zone 'Europe/Oslo')::time<>'06:00' then raise exception 'Wrong first start %',plan.next_start_at; end if;
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','',true);
 if private.roll_club_weekly_plans()<>0 then raise exception 'Started too early'; end if;

 -- The hand-made challenge above keeps its week.
 update public.community_club_weekly_plans set next_start_at=now()-interval '2 minutes' where group_id=club;
 if private.roll_club_weekly_plans()<>0 then raise exception 'Two weekly challenges at once'; end if;
 select * into plan from public.community_club_weekly_plans where group_id=club;
 if plan.next_index<>0 or plan.next_start_at<=now() then raise exception 'The plan did not wait a week'; end if;

 update public.community_group_challenges set status='cancelled' where id=made;
 due:=now()-interval '2 minutes';
 update public.community_club_weekly_plans set next_start_at=due where group_id=club;
 if private.roll_club_weekly_plans()<>1 then raise exception 'The plan did not start'; end if;
 select * into strict started from public.community_group_challenges where group_id=club and title='Dugnaden';
 if started.starts_at<>due or started.creator_id<>boss or started.metric<>'active_minutes' or started.image_url<>'athlth-asset://GoalRunning'
 or to_char(started.ends_at at time zone 'Europe/Oslo','HH24:MI:SS')<>'23:59:59'
 or (select featured_challenge_id from public.community_groups where id=club) is distinct from started.id
 then raise exception 'Planned challenge was saved wrong'; end if;
 if (select count(*) from public.social_inbox_events where entity_id=started.id and recipient_id=boss)<>1
 or (select count(*) from public.social_inbox_events where entity_id=started.id and recipient_id=mate)<>1
 then raise exception 'Wrong start notices'; end if;
 select * into plan from public.community_club_weekly_plans where group_id=club;
 if plan.next_index<>1 or not plan.enabled then raise exception 'Next in line is wrong'; end if;

 -- The list ends when it does not repeat.
 update public.community_group_challenges set status='cancelled' where id=started.id;
 update public.community_club_weekly_plans set next_start_at=due where group_id=club;
 if private.roll_club_weekly_plans()<>1 then raise exception 'The second did not start'; end if;
 if not (select goal_per_member from public.community_group_challenges where group_id=club and title='Løftet')
 or (select goal_per_member from public.community_group_challenges where id=started.id)
 then raise exception 'The plan lost whose goal it is'; end if;
 select * into plan from public.community_club_weekly_plans where group_id=club;
 if plan.enabled or plan.next_index<>0 then raise exception 'The list should have ended'; end if;

 -- Only members see the plan.
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 if (select count(*) from public.community_club_weekly_plans where group_id=club)<>1 then raise exception 'Member cannot see the plan'; end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',outsider,'role','authenticated')::text,true);
 if exists(select 1 from public.community_club_weekly_plans where group_id=club) then raise exception 'Outsider sees the plan'; end if;
 execute 'reset role';
end $test$;
-- Summer and winter time keep the same clock time.
do $$ begin
 if private.next_club_week_start('2027-03-22 06:00+01',1,360,'Europe/Oslo')<>'2027-03-29 06:00+02'
 or private.next_club_week_start('2027-03-24 12:00+01',3,360,'Europe/Oslo')<>'2027-03-31 06:00+02'
 or private.club_week_end('2027-03-22 06:00+01',7,'Europe/Oslo')<>'2027-03-28 23:59:59+02'
 then raise exception 'Clock change moved the weekly start'; end if;
end $$;
rollback;
