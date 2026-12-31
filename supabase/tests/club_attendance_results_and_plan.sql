-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 club uuid:=gen_random_uuid(); boss uuid:=gen_random_uuid(); coach uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 mapped uuid:=gen_random_uuid(); plain uuid:=gen_random_uuid(); weekly uuid:=gen_random_uuid(); later uuid:=gen_random_uuid();
 begun timestamptz:=now()-interval '30 minutes'; r jsonb; n integer; blocked boolean; item uuid; person uuid;
begin
 if has_function_privilege('anon','public.club_session_check_in(uuid,timestamptz,boolean)','execute')
 or has_function_privilege('anon','public.club_session_results(uuid,timestamptz)','execute')
 or has_table_privilege('authenticated','public.community_group_event_attendance','insert')
 or has_table_privilege('authenticated','public.community_group_training_plans','insert')
 or has_table_privilege('anon','public.community_group_event_attendance','select')
 then raise exception 'Permission mismatch'; end if;

 perform set_config('request.jwt.claim.sub',boss::text,true);
 insert into auth.users(id) values(boss),(coach),(mate),(a),(b),(c),(outsider);
 insert into public.profiles(id) values(boss),(coach),(mate),(a),(b),(c),(outsider) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(club,boss,'Test Club','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(club,boss,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role)
 values(club,coach,'member'),(club,mate,'member'),(club,a,'member'),(club,b,'member'),(club,c,'member');
 insert into public.community_group_captains(group_id,user_id,starts_at) values(club,coach,now()-interval '1 day');
 insert into public.community_group_events(id,group_id,creator_id,title,activity_type,starts_at,ends_at,meeting_name,meeting_lat,meeting_long,repeat_rule) values
  (mapped,club,boss,'Mapped','running',begun,begun+interval '1 hour','Place',59.9,10.7,null),
  (plain,club,boss,'Plain','running',begun,null,'Hall',null,null,null),
  (weekly,club,boss,'Weekly','strength',begun-interval '21 days',null,'Hall',null,null,'weekly'),
  (later,club,boss,'Later','running',now()+interval '3 hours',null,'Hall',null,null,null);

 -- The member checks in, near the place when there is one.
 perform set_config('request.jwt.claim.sub',mate::text,true);
 blocked:=false;
 begin perform public.club_session_check_in(mapped,begun,false);
 exception when raise_exception then blocked:=sqlerrm='Not at the meeting point'; end;
 if not blocked then raise exception 'Checked in from far away'; end if;
 perform public.club_session_check_in(mapped,begun,true);
 perform public.club_session_check_in(mapped,begun,true);
 perform public.club_session_check_in(plain,begun);
 blocked:=false;
 begin perform public.club_session_check_in(later,now()+interval '3 hours');
 exception when raise_exception then blocked:=sqlerrm='Check-in is closed'; end;
 if not blocked then raise exception 'Checked in hours before the start'; end if;
 blocked:=false;
 begin perform public.club_session_mark(mapped,begun,array[a],true);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A member ticked someone else'; end if;

 -- A weekly session has one list for each week. An hour of summer time is fine.
 perform public.club_session_check_in(weekly,begun+interval '1 hour');
 if not exists(select 1 from public.community_group_event_attendance where event_id=weekly and user_id=mate
   and held_on=(begun at time zone 'UTC')::date) then raise exception 'Wrong week'; end if;
 blocked:=false;
 begin perform public.club_session_check_in(weekly,begun-interval '2 days');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Checked in on a day without a session'; end if;

 perform set_config('request.jwt.claim.sub',outsider::text,true);
 blocked:=false;
 begin perform public.club_session_check_in(plain,begun);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Someone outside the club checked in'; end if;

 -- The coach ticks, also for last week, but never people outside the club.
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform public.club_session_mark(mapped,begun,array[mate,a,outsider],true);
 perform public.club_session_mark(weekly,begun-interval '7 days',array[a],true);
 select count(*) into n from public.community_group_event_attendance where event_id=mapped;
 if n<>2 then raise exception 'Expected two people, got %',n; end if;
 if (select source from public.community_group_event_attendance where event_id=mapped and user_id=mate)<>'self'
 then raise exception 'The tick replaced the check-in'; end if;
 blocked:=false;
 begin perform public.club_session_mark(weekly,begun-interval '21 days',array[a],true);
 exception when raise_exception then blocked:=sqlerrm='Attendance is closed'; end;
 if not blocked then raise exception 'Ticked three weeks later'; end if;

 -- A tick by the coach is taken back by the coach only.
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.club_session_check_out(mapped,begun);
 if not exists(select 1 from public.community_group_event_attendance where event_id=mapped and user_id=a)
 then raise exception 'The member removed a tick'; end if;
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform public.club_session_check_out(plain,begun);
 if exists(select 1 from public.community_group_event_attendance where event_id=plain)
 then raise exception 'The check-in stayed'; end if;

 -- Results: own and shared by name, the others only when they are three.
 foreach person in array array[mate,a,b,c] loop
  insert into public.community_group_member_workouts(group_id,user_id,workout_id,completed_at,activity,distance_meters,duration_seconds)
  values(club,person,gen_random_uuid(),now(),'running',5000,1500),
        (club,person,gen_random_uuid(),now(),'strength',null,600),
        (club,person,gen_random_uuid(),now()-interval '1 day','running',9000,3000);
 end loop;
 r:=public.club_session_results(mapped,begun);
 if (r->>'people')::int<>1 or (r->>'meters')::float<>5000 or (r->>'seconds')::int<>1500
 or jsonb_array_length(r->'rows')<>1 or r->'rows'->0->>'user_id'<>mate::text
 then raise exception 'One hidden result could be worked out: %',r; end if;
 update public.community_group_members set shares_records=true where group_id=club and user_id=a;
 r:=public.club_session_results(mapped,begun);
 if (r->>'people')::int<>2 or jsonb_array_length(r->'rows')<>2 then raise exception 'Shared result missing: %',r; end if;
 update public.community_group_members set shares_records=false where group_id=club and user_id=a;
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform public.club_session_mark(mapped,begun,array[b,c],true);
 r:=public.club_session_results(mapped,begun);
 if (r->>'people')::int<>4 or (r->>'meters')::float<>20000 or jsonb_array_length(r->'rows')<>0
 then raise exception 'Totals mismatch: %',r; end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 blocked:=false;
 begin perform public.club_session_results(mapped,begun);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Results leaked'; end if;

 -- The plan of the club starts on a Monday and is chosen by those who coach.
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',coach,'role','authenticated')::text,true);
 perform public.community_group_share_own_content_v1(club,'plan',gen_random_uuid(),'Plan','{"title":"Plan"}');
 select id into item from public.community_group_library_items where group_id=club;
 perform public.set_club_training_plan(club,item,current_date,6);
 if not exists(select 1 from public.community_group_training_plans where group_id=club and weeks=6
   and extract(isodow from starts_on)=1 and starts_on<=current_date and starts_on>current_date-7)
 then raise exception 'The plan does not start on the Monday'; end if;
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.set_club_training_plan(club);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A member ended the plan'; end if;
 set local role authenticated;
 if (select count(*) from public.community_group_training_plans where group_id=club)<>1
 or (select count(*) from public.community_group_event_attendance where event_id=mapped)<>4
 then raise exception 'A member cannot read the club'; end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',outsider,'role','authenticated')::text,true);
 if exists(select 1 from public.community_group_training_plans where group_id=club)
 or exists(select 1 from public.community_group_event_attendance where group_id=club)
 then raise exception 'The club leaked'; end if;
 reset role;
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform public.set_club_training_plan(club);
 if exists(select 1 from public.community_group_training_plans where group_id=club) then raise exception 'The plan stayed'; end if;
end $test$;
rollback;
