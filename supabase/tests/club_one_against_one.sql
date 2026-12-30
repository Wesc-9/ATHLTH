-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); boss uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid();
 made uuid; found_row public.arena_club_match_proposals%rowtype; refused boolean; mode text;
begin
 insert into auth.users(id) values(boss),(rival);
 insert into public.profiles(id) values(boss),(rival) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,boss,'Test Home','Test fixture','Oslo','public','open',false),(away,rival,'Test Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(home,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);

 made:=public.arena_propose_club_match_v4(home,away,'One duel','team',now()+interval '4 days',now()+interval '6 days','points','repetitions',1,null,
  now()+interval '2 days',now()+interval '3 days','manual','cancel',1,false,false);
 select * into strict found_row from public.arena_club_match_proposals where id=made;
 if found_row.team_size<>1 or found_row.minimum_team_size<>1 or found_row.aggregation<>'points' then raise exception 'One against one was changed'; end if;

 -- A team of one makes no sense when the team is what counts.
 foreach mode in array array['average','total','best'] loop
  refused:=false;
  begin perform public.arena_propose_club_match_v4(home,away,'Team of one','team',now()+interval '4 days',now()+interval '6 days',mode,'repetitions',1,null,
   now()+interval '2 days',now()+interval '3 days','manual','cancel',1,false,false);
  exception when raise_exception then refused:=true; end;
  if not refused then raise exception 'A team of one was accepted for %',mode; end if;
 end loop;
 -- A larger team still cannot start with one.
 refused:=false;
 begin perform public.arena_propose_club_match_v4(home,away,'Three duels','team',now()+interval '4 days',now()+interval '6 days','points','repetitions',3,null,
  now()+interval '2 days',now()+interval '3 days','manual','normal',1,false,false);
 exception when raise_exception then refused:=true; end;
 if not refused then raise exception 'The minimum was ignored'; end if;
end $test$;
rollback;
