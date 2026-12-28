-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid();
 boss uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid();
 fixture uuid:=gen_random_uuid(); note uuid; exercise uuid; n integer;
begin
 if has_table_privilege('anon','public.arena_club_match_messages','select')
 or has_column_privilege('authenticated','public.arena_club_match_messages','sender_id','insert')
 or has_table_privilege('authenticated','private.arena_club_match_notices','select')
 then raise exception 'Permission mismatch'; end if;

 perform set_config('request.jwt.claim.sub',boss::text,true);
 insert into auth.users(id) values(boss),(rival),(mate);
 insert into public.profiles(id) values(boss),(rival),(mate) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,boss,'Test Home','Test fixture','Oslo','public','open',false),
       (away,rival,'Test Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(home,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(home,mate,'member');

 select e.id into strict exercise from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category in ('strength','core','strength-endurance','carry','conditioning') order by e.id limit 1;
 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
  format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,
  registration_deadline,lineup_deadline,schedule_state,exercise_id)
 values(fixture,home,away,'Test Home','Test Away','Fixture','team',now()+interval '7 days',now()+interval '8 days',
  'pending',boss,3,'handicap',2,'total','repetitions',now()+interval '3 days',now()+interval '5 days','registration',exercise);
 update public.arena_club_match_proposals set status='accepted' where id=fixture;

 -- The captain picking themselves is silent; a picked team-mate is told once.
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot) values(fixture,home,boss,1),(fixture,home,mate,2);
 delete from public.arena_club_match_roster where match_id=fixture and user_id=mate;
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot) values(fixture,home,mate,2);
 select count(*) into n from public.social_inbox_events
  where entity_id=fixture and title='Du er tatt ut på laget 💪' and recipient_id=mate;
 if n<>1 then raise exception 'Picked player should be told once, got %', n; end if;
 select count(*) into n from public.social_inbox_events
  where entity_id=fixture and title='Du er tatt ut på laget 💪' and recipient_id=boss;
 if n<>0 then raise exception 'No notice for picking yourself'; end if;

 -- Team chat: own club only.
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 perform set_config('request.jwt.claim.sub',mate::text,true);
 execute 'set local role authenticated';
 insert into public.arena_club_match_messages(match_id,club_id,body) values(fixture,home,'Klar til kamp');
 select id into strict note from public.arena_club_match_messages where match_id=fixture;
 begin
  insert into public.arena_club_match_messages(match_id,club_id,body) values(fixture,away,'Feil rom');
  raise exception 'Wrote in the other club''s room';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claims',json_build_object('sub',rival,'role','authenticated')::text,true);
 perform set_config('request.jwt.claim.sub',rival::text,true);
 select count(*) into n from public.arena_club_match_messages where match_id=fixture;
 if n<>0 then raise exception 'Opponent can read the team chat'; end if;
 delete from public.arena_club_match_messages where id=note;
 execute 'reset role';
 if not exists(select 1 from public.arena_club_match_messages where id=note)
 then raise exception 'Opponent removed a message'; end if;

 -- Reporting and removal.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform public.athlth_report_club_content(home,'match_message',note,'spam');
 if not exists(select 1 from public.community_content_reports where target_type='match_message' and target_id=note)
 then raise exception 'Report was not stored'; end if;

 update public.arena_club_match_proposals set schedule_state='completed' where id=fixture;
 select count(*) into n from public.social_inbox_events where entity_id=fixture and title='Klubbkampen er ferdig 🏁';
 if n<>3 then raise exception 'Every member should get the result once, got %', n; end if;
end $test$;
rollback;
