-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 club uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); fixture uuid:=gen_random_uuid();
 boss uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid(); auto uuid:=gen_random_uuid(); quiet uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid();
 shared uuid:=gen_random_uuid(); alone uuid:=gen_random_uuid(); empty uuid:=gen_random_uuid();
 running uuid:=gen_random_uuid(); late uuid:=gen_random_uuid();
 exercise uuid; n integer; body text; blocked boolean;
begin
 if has_function_privilege('anon','public.set_club_weekly_auto_join(uuid,boolean)','execute')
 or has_function_privilege('authenticated','private.finish_club_weekly_challenges()','execute')
 or has_function_privilege('authenticated','private.notify_club_coach(uuid,uuid,text,timestamptz,timestamptz)','execute')
 then raise exception 'Permission mismatch'; end if;
 insert into auth.users(id) values(boss),(rival),(auto),(quiet),(mate);
 insert into public.profiles(id) values(boss),(rival),(auto),(quiet),(mate) on conflict(id) do nothing;
 insert into public.athlth_account_preferences(user_id,key,value) values(mate,'settings.language','"en"'::jsonb);
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(club,boss,'Test Home','Test fixture','Oslo','public','open',false),(away,rival,'Test Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(club,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(club,auto,'member'),(club,quiet,'member'),(club,mate,'member');

 -- Joining every week also joins the one that runs, and the next ones.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 insert into public.community_group_challenges(id,group_id,creator_id,title,summary,metric,target_value,starts_at,ends_at,challenge_kind,status,join_required)
 values(shared,club,boss,'Shared','','workouts',3,now()-interval '2 days',now()+interval '2 days','weekly','upcoming',true);
 perform set_config('request.jwt.claim.sub',auto::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',auto,'role','authenticated')::text,true);
 perform public.set_club_weekly_auto_join(club,true);
 perform set_config('request.jwt.claim.sub',quiet::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',quiet,'role','authenticated')::text,true);
 perform public.set_club_weekly_auto_join(club,true);
 perform set_config('request.jwt.claim.sub',rival::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',rival,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.set_club_weekly_auto_join(club,true);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'An outsider joined'; end if;
 insert into public.community_group_notification_preferences(group_id,user_id,challenges) values(club,quiet,false);
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 insert into public.community_group_challenges(id,group_id,creator_id,title,summary,metric,target_value,starts_at,ends_at,challenge_kind,status,join_required,goal_per_member)
 values(alone,club,boss,'Alone','','workouts',2,now()-interval '9 days',now()-interval '10 hours','weekly','upcoming',true,true),
       (empty,club,boss,'Empty','','workouts',2,now()-interval '9 days',now()-interval '10 hours','weekly','upcoming',true,false);
 select count(*) into n from public.community_group_challenge_participants p
  where p.status='joined' and p.user_id in (boss,auto,quiet,mate) and p.challenge_id in (shared,alone,empty);
 if n<>12 then raise exception 'Weekly join mismatch: %',n; end if;
 if exists(select 1 from public.community_group_challenge_participants where challenge_id in (shared,alone,empty) and user_id=rival) then raise exception 'An outsider takes part'; end if;
 delete from public.social_inbox_events where recipient_id in (boss,rival,auto,quiet,mate);

 -- The goal is reached while the week runs, and is told once.
 insert into public.community_group_challenge_workouts(challenge_id,user_id,workout_id,contribution) values(shared,auto,gen_random_uuid(),2),(alone,auto,gen_random_uuid(),2),(alone,mate,gen_random_uuid(),1);
 perform private.finish_club_weekly_challenges();
 if exists(select 1 from public.social_inbox_events where entity_id=shared) then raise exception 'Told before the goal'; end if;
 insert into public.community_group_challenge_workouts(challenge_id,user_id,workout_id,contribution) values(shared,auto,gen_random_uuid(),1);
 perform private.finish_club_weekly_challenges();
 perform private.finish_club_weekly_challenges();
 select count(*) into n from public.social_inbox_events where entity_id=shared;
 if n<>3 then raise exception 'Goal notice mismatch: %',n; end if;
 select message into strict body from public.social_inbox_events where entity_id=shared and recipient_id=auto;
 if body<>'Shared: målet på 3 økter er nådd.' then raise exception 'Goal text: %',body; end if;

 -- The week that ended.
 select message into strict body from public.social_inbox_events where entity_id=alone and recipient_id=auto;
 if body<>'1 av 4 nådde målet. Du fikk 2 økter.' then raise exception 'Own goal text: %',body; end if;
 select message into strict body from public.social_inbox_events where entity_id=alone and recipient_id=mate;
 if body<>'1 of 4 reached the goal. You got 1 workout.' then raise exception 'English text: %',body; end if;
 if exists(select 1 from public.social_inbox_events where recipient_id=quiet or entity_id=empty) then raise exception 'Someone was disturbed'; end if;
 if (select detail from public.community_group_activity where entity_id=alone and kind='challenge_finished') is distinct from '1 / 4 members' then raise exception 'Log mismatch'; end if;
 -- The shared one ends too.
 alter table public.community_group_challenges disable trigger user;
 update public.community_group_challenges set ends_at=now()-interval '10 hours' where id=shared;
 alter table public.community_group_challenges enable trigger user;
 perform private.finish_club_weekly_challenges();
 perform private.finish_club_weekly_challenges();
 select count(*) into n from public.social_inbox_events where entity_id=shared and recipient_id=auto;
 if n<>2 then raise exception 'Summary count: %',n; end if;
 if not exists(select 1 from public.social_inbox_events where entity_id=shared
  and message='Vi klarte det: 3 økter, målet var 3 økter. Du bidro med 3 økter.') then raise exception 'Summary text mismatch'; end if;

 -- Coaches are told by others, not by themselves.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 perform public.community_set_captain(club,boss,null,now(),null);
 perform public.community_set_captain(club,mate,null,now(),null);
 perform public.community_set_captain(club,auto,null,now()-interval '20 days',now()+interval '2 days');
 if exists(select 1 from public.social_inbox_events where entity_type='community_group_coach' and recipient_id=boss) then raise exception 'Told about own change'; end if;
 select message into strict body from public.social_inbox_events where entity_type='community_group_coach' and recipient_id=mate;
 if body not like 'You are now a coach in the club. %' then raise exception 'Coach text: %',body; end if;
 if private.remind_club_coaches()<1 then raise exception 'No reminder'; end if;
 perform private.remind_club_coaches();
 select count(*) into n from public.social_inbox_events where entity_type='community_group_coach' and recipient_id=auto and message like 'Trenerrollen din varer til %';
 if n<>1 then raise exception 'Reminder mismatch: %',n; end if;

 select e.id into strict exercise from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category in ('strength','core','strength-endurance','carry','conditioning') order by e.id limit 1;
 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
  format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,
  registration_deadline,lineup_deadline,schedule_state,exercise_id)
 values(fixture,club,away,'Test Home','Test Away','Fixture','team',now()+interval '7 days',now()+interval '8 days',
  'pending',boss,3,'handicap',2,'total','repetitions',now()+interval '3 days',now()+interval '5 days','registration',exercise);
 perform public.arena_set_match_coach(fixture,club,auto);
 perform public.arena_set_match_coach(fixture,club,auto);
 select count(*) into n from public.social_inbox_events where entity_id=fixture and recipient_id=auto and title='Du er trener for laget'
  and message like 'Test Home mot Test Away. Ta ut laget før %';
 if n<>1 then raise exception 'Match coach notice mismatch: %',n; end if;
 -- A new member is in the week that runs. Whoever leaves a week stays out of it.
 insert into public.community_group_challenges(id,group_id,creator_id,title,summary,metric,target_value,starts_at,ends_at,challenge_kind,status,join_required)
 values(running,club,boss,'Running','','workouts',3,now()-interval '1 day',now()+interval '3 days','weekly','upcoming',true);
 update public.community_group_challenge_participants set status='left' where challenge_id=running and user_id=mate;
 insert into auth.users(id) values(late);
 insert into public.profiles(id) values(late) on conflict(id) do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(club,late,'member');
 if (select status from public.community_group_challenge_participants where challenge_id=running and user_id=late) is distinct from 'joined' then raise exception 'The new member is not in'; end if;
 if exists(select 1 from public.community_group_challenge_participants where challenge_id in (alone,empty) and user_id=late) then raise exception 'Joined a week that is over'; end if;
 if (select status from public.community_group_challenge_participants where challenge_id=running and user_id=mate) is distinct from 'left' then raise exception 'Someone was put back'; end if;
end $test$;
rollback;
