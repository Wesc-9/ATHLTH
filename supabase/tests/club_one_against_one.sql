-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); boss uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid();
 made uuid; found_row public.arena_club_match_proposals%rowtype; refused boolean; mode text;
 exercise uuid; event uuid; who uuid; organizer uuid; coach uuid:=gen_random_uuid();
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
 update public.arena_club_match_proposals set status='cancelled' where challenger_club_id=home;

 -- One from each all the way to the start. The home club's coach does not play.
 insert into auth.users(id) values(coach);
 insert into public.profiles(id) values(coach) on conflict(id) do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(home,coach,'admin');
 -- Nobody follows anyone, and the rival takes no invitations. The yes to the
 -- match is enough.
 insert into public.profile_social_settings(user_id,allow_challenge_invites) values(rival,'nobody')
 on conflict(user_id) do update set allow_challenge_invites='nobody';
 select e.id into strict exercise from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category in ('strength','core','strength-endurance','carry','conditioning') order by e.id limit 1;
 foreach organizer in array array[boss,coach] loop
  made:=gen_random_uuid();
  insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
   format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,exercise_id,
   registration_deadline,lineup_deadline,schedule_state)
  values(made,home,away,'Test Home','Test Away','One duel','team',now()+interval '1 hour',now()+interval '2 days','accepted',boss,
   1,'cancel',1,'points','repetitions',exercise,now()+interval '10 minutes',now()+interval '20 minutes','selection');
  insert into public.arena_club_match_roster(match_id,club_id,user_id,slot,response)
  values(made,home,boss,1,'accepted'),(made,away,rival,1,'accepted');
  insert into private.arena_club_representation(scope_id,user_id,club_id) values(made,boss,home),(made,rival,away) on conflict do nothing;
  insert into public.arena_club_match_locks(match_id,club_id) values(made,home),(made,away);
  perform set_config('request.jwt.claim.sub',organizer::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',organizer,'role','authenticated')::text,true);
  -- A block still stops it.
  refused:=false;
  begin
   insert into public.user_blocks(blocker_id,blocked_id) values(rival,organizer);
   perform public.arena_prepare_club_event(made,home);
  exception when raise_exception then
   if sqlerrm<>'One or more athletes cannot receive this invitation' then raise; end if;
   refused:=true;
  end;
  if not refused then raise exception 'A block was ignored'; end if;
  event:=public.arena_prepare_club_event(made,home);
  -- The yes counts for this match only, not for other competitions.
  refused:=false;
  begin perform public.athlth_tournament_create('Something else','league',null,null,4,2,array[rival],array[]::text[]);
  exception when raise_exception then
   if sqlerrm<>'One or more athletes cannot receive this invitation' then raise; end if;
   refused:=true;
  end;
  if not refused then raise exception 'The invitation setting was ignored'; end if;
  if (select race_rules->>'clubDuel' from public.athlth_tournaments where id=event) is distinct from 'true' then raise exception 'Not marked as a duel'; end if;
  if (select count(*) from public.athlth_tournament_entries where tournament_id=event)<>2 then raise exception 'Not two athletes'; end if;
  foreach who in array array[boss,rival] loop
   perform set_config('request.jwt.claim.sub',who::text,true);
   perform set_config('request.jwt.claims',json_build_object('sub',who,'role','authenticated')::text,true);
   if exists(select 1 from public.athlth_tournament_entries where tournament_id=event and user_id=who and response='invited') then
    perform public.athlth_tournament_respond(event,true); end if;
   perform public.athlth_tournament_acknowledge_rules(event);
  end loop;
  perform public.arena_approve_club_event_link(made,away);
  -- The agreed time comes, for the match and its event alike.
  alter table public.arena_club_match_proposals disable trigger user;
  update public.arena_club_match_proposals set registration_deadline=now()-interval '3 seconds',lineup_deadline=now()-interval '2 seconds',
   starts_at=now()-interval '1 second',schedule_state='ready' where id=made;
  alter table public.arena_club_match_proposals enable trigger user;
  update public.athlth_tournaments set planned_starts_at=now()-interval '1 second' where id=event;
  perform set_config('request.jwt.claim.sub','',true);
  perform set_config('request.jwt.claims','',true);
  perform private.athlth_competition_start_internal(event);
  if (select status from public.athlth_tournaments where id=event) is distinct from 'active' then raise exception 'One against one did not start'; end if;
 end loop;
end $test$;
rollback;
