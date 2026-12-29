-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); match uuid; cup uuid;
 boss uuid:=gen_random_uuid(); admin_user uuid:=gen_random_uuid(); coach uuid:=gen_random_uuid(); earlier uuid:=gen_random_uuid(); member uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid();
 person uuid; sprint uuid; run uuid; lift uuid; n integer; blocked boolean; setup jsonb; form text; guests uuid[];
begin
 if has_function_privilege('authenticated','private.can_start_club_competition(uuid)','execute')
 or has_function_privilege('anon','public.arena_propose_club_match(uuid,uuid,text,text,timestamptz,timestamptz)','execute')
 then raise exception 'Permission mismatch'; end if;
 insert into auth.users(id) values(boss),(admin_user),(coach),(earlier),(member),(rival);
 insert into public.profiles(id) values(boss),(admin_user),(coach),(earlier),(member),(rival) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,boss,'Test Home','Test fixture','Oslo','public','open',true),(away,rival,'Test Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(home,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(home,admin_user,'admin'),(home,coach,'member'),(home,earlier,'member'),(home,member,'member');
 insert into public.community_group_captains(group_id,user_id,starts_at,ends_at) values(home,coach,now()-interval '1 day',null),(home,earlier,now()-interval '9 days',now()-interval '1 day');

 foreach person in array array[boss,admin_user,coach] loop
  perform set_config('request.jwt.claim.sub',person::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',person,'role','authenticated')::text,true);
  match:=public.arena_propose_club_match(home,away,'Fixture','team',now()+interval '7 days',now()+interval '8 days');
  perform public.arena_set_match_coach(match,home,member);
  perform public.arena_respond_club_match(match,'cancelled');
 end loop;
 foreach person in array array[member,earlier] loop
  perform set_config('request.jwt.claim.sub',person::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',person,'role','authenticated')::text,true);
  blocked:=false;
  begin perform public.arena_propose_club_match(home,away,'Fixture','team',now()+interval '7 days',now()+interval '8 days');
  exception when raise_exception then blocked:=true; end;
  if not blocked then raise exception 'Someone without a role started a match'; end if;
  blocked:=false;
  begin perform public.athlth_tournament_create('Fixture','league',home,null,4,2,array[boss],array[]::text[]);
  exception when raise_exception then blocked:=sqlerrm='Only owners, admins and coaches may create club tournaments'; end;
  if not blocked then raise exception 'Someone without a role started a competition'; end if;
 end loop;
 -- A coach does not answer for the club.
 perform set_config('request.jwt.claim.sub',rival::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',rival,'role','authenticated')::text,true);
 match:=public.arena_propose_club_match(away,home,'Fixture','team',now()+interval '7 days',now()+interval '8 days');
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',coach,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.arena_respond_club_match(match,'accepted');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A coach answered for the club'; end if;

 -- The same list of exercises, sprints included, in every format.
 insert into public.profile_follows(follower_id,following_id) values(coach,boss),(boss,coach) on conflict do nothing;
 sprint:=public.athlth_competition_cardio_target('running',false,'distance',100);
 run:=public.athlth_competition_cardio_target('running',false,'distance',5000);
 select e.id into strict lift from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category='strength' order by e.id limit 1;
 foreach form in array array['duel','single','league','cup'] loop
  guests:=case form when 'duel' then array[boss] else array[boss,admin_user,member] end;
  setup:=jsonb_build_object('singleEventMode',form in ('duel','single'),'startMode','when_ready','unlock','interval','every',7,'unit','day',
   'selectedExerciseIDs',jsonb_build_array(sprint,run,lift),
   'raceRules',jsonb_strip_nulls(jsonb_build_object('discipline','workout','recordingDevice','any','scoringMode','ranking','pointsPerExercise',1,'reviewHours',48,
    'duelMode',case when form='duel' then true end,'exerciseScoringVersion',case when form in ('duel','single') then 2 end)));
  cup:=public.athlth_tournament_create_competition('Fixture '||form,case form when 'cup' then 'cup' else 'league' end,
   case when form='duel' then null else home end,null,4,2,guests,array[]::text[],'owner',3,null,null,false,array['running','strength'],'owner',
   7,48,'all',array[]::integer[],'opponent',false,form in ('league','cup'),3,1,setup);
  select count(*) into n from public.athlth_tournament_exercise_candidates c where c.tournament_id=cup and c.selected_position between 1 and 3;
  if n<>3 then raise exception 'Exercise list mismatch in %: %',form,n; end if;
 end loop;
end $test$;
rollback;
