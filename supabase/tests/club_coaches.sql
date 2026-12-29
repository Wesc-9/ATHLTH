-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); fixture uuid:=gen_random_uuid(); other uuid:=gen_random_uuid();
 boss uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid(); coach uuid:=gen_random_uuid(); guest uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid();
 exercise uuid; role_id uuid; mine jsonb; n integer; blocked boolean;
begin
 if has_function_privilege('anon','public.community_set_captain(uuid,uuid,uuid,timestamptz,timestamptz,uuid)','execute')
 or has_function_privilege('authenticated','private.arena_club_can_select_match(uuid,uuid,uuid)','execute')
 or has_function_privilege('anon','public.arena_set_club_roster(uuid,uuid,uuid[])','execute')
 then raise exception 'Permission mismatch'; end if;
 insert into auth.users(id) values(boss),(rival),(coach),(guest),(mate);
 insert into public.profiles(id) values(boss),(rival),(coach),(guest),(mate) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,boss,'Test Home','Test fixture','Oslo','public','open',false),(away,rival,'Test Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(home,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(home,coach,'member'),(home,guest,'member'),(home,mate,'member');
 select e.id into strict exercise from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category in ('strength','core','strength-endurance','carry','conditioning') order by e.id limit 1;

 -- Two people can coach at the same time, but nobody has the same role twice.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 -- The way older app versions call it.
 perform public.community_set_captain(p_club=>home,p_user=>coach,p_exercise=>null,p_starts=>now()-interval '1 minute',p_ends=>now()+interval '30 days');
 perform public.community_set_captain(home,mate,null,now(),null);
 perform public.community_remove_captain(c.id) from public.community_group_captains c where c.group_id=home and c.user_id=mate;
 blocked:=false;
 begin perform public.community_set_captain(home,coach,null,now(),null);
 exception when raise_exception then blocked:=sqlerrm='Captain periods overlap'; end;
 if not blocked then raise exception 'The same role was given twice'; end if;
 -- A change replaces the role.
 select id into strict role_id from public.community_group_captains where group_id=home and user_id=coach;
 perform public.community_set_captain(home,coach,null,now()-interval '1 minute',now()+interval '7 days',role_id);
 select count(*) into n from public.community_group_captains where group_id=home and ends_at=now()+interval '7 days';
 if n<>1 or exists(select 1 from public.community_group_captains where id=role_id) then raise exception 'The role was not changed'; end if;
 blocked:=false;
 begin perform public.community_set_captain(home,mate,null,now(),null,(select id from public.community_group_captains where group_id=home));
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'The role of someone else was replaced'; end if;

 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
  format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,
  registration_deadline,lineup_deadline,schedule_state,exercise_id)
 values(fixture,home,away,'Test Home','Test Away','Fixture','team',now()+interval '7 days',now()+interval '8 days',
  'pending',boss,3,'handicap',2,'total','repetitions',now()+interval '3 days',now()+interval '5 days','registration',exercise);
 -- The coach can be chosen before the other club has answered.
 perform public.arena_set_match_coach(fixture,home,guest);
 update public.arena_club_match_proposals set status='accepted' where id=fixture;
 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
  format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,
  registration_deadline,lineup_deadline,schedule_state,exercise_id)
 values(other,home,away,'Test Home','Test Away','Other','team',now()+interval '17 days',now()+interval '18 days',
  'pending',boss,3,'handicap',2,'total','repetitions',now()+interval '13 days',now()+interval '15 days','registration',exercise);
 update public.arena_club_match_proposals set status='accepted' where id=other;

 mine:=public.arena_club_match_lobby(fixture)->'teams'->0;
 if mine->'coach'->>'user_id' is distinct from guest::text or mine->'coach'->>'source'<>'match'
 or mine->>'captain' is not null then raise exception 'Match coach mismatch: %',mine; end if;
 mine:=public.arena_club_match_lobby(other)->'teams'->0;
 if mine->'coach'->>'user_id' is distinct from coach::text or mine->'coach'->>'source'<>'club'
 or mine->>'captain' is not null then raise exception 'Club coach mismatch: %',mine; end if;

 -- The match coach picks the team, in that match and for that club only.
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',guest,'role','authenticated')::text,true);
 perform public.arena_set_club_roster(fixture,home,array[mate,guest]);
 if (select count(*) from public.arena_club_match_roster where match_id=fixture and club_id=home)<>2 then raise exception 'Team was not saved'; end if;
 perform public.arena_set_club_reserves(fixture,home,array[boss]);
 blocked:=false;
 begin perform public.arena_set_club_roster(other,home,array[mate]);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'The match coach picked the team in another match'; end if;
 blocked:=false;
 begin perform public.arena_set_club_roster(fixture,away,array[rival]);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'The match coach picked the team of the other club'; end if;
 blocked:=false;
 begin perform public.arena_set_match_coach(fixture,home,mate);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A coach chose the coach'; end if;
 blocked:=false;
 begin perform public.community_set_captain(home,guest,null,now(),null);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A member became coach alone'; end if;

 -- The coach of the club still can, and one who has left cannot.
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',coach,'role','authenticated')::text,true);
 perform public.arena_set_club_roster(other,home,array[mate]);
 delete from public.community_group_members where group_id=home and user_id=guest;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',guest,'role','authenticated')::text,true);
 if private.arena_club_can_select_match(fixture,home,exercise) then raise exception 'A former member picks the team'; end if;
end $test$;
rollback;
