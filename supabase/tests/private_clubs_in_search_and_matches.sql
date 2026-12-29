-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 secret uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); fixture uuid;
 boss uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid(); hidden_mate uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid();
 found_club public.community_groups%rowtype; answer jsonb; side jsonb; exercise uuid; n integer;
begin
 if has_function_privilege('anon','public.club_cards(text,uuid[])','execute')
 or has_function_privilege('anon','public.club_visible_members(uuid)','execute') then raise exception 'Permission mismatch'; end if;
 insert into auth.users(id) values(boss),(mate),(hidden_mate),(rival);
 insert into public.profiles(id) values(boss),(mate),(hidden_mate),(rival) on conflict(id) do nothing;
 insert into public.profile_social_settings(user_id,profile_visibility) values(boss,'public'),(mate,'public'),(hidden_mate,'private')
  on conflict(user_id) do update set profile_visibility=excluded.profile_visibility;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(secret,boss,'Zzqx Secret','Only for members zzqw','Oslo','private','approval',false),(away,rival,'Zzqx Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(secret,boss,'owner'),(away,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(secret,mate,'member'),(secret,hidden_mate,'member');

 -- Found by name, without telling who is in it.
 perform set_config('request.jwt.claim.sub',rival::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',rival,'role','authenticated')::text,true);
 select count(*) into n from public.club_cards('zzqx');
 if n<>2 then raise exception 'Search mismatch: %',n; end if;
 if exists(select 1 from public.club_cards('zzqw')) then raise exception 'The text of a private club was searched'; end if;
 if exists(select 1 from public.club_cards('z')) then raise exception 'One letter lists clubs'; end if;
 select * into strict found_club from public.club_cards(null,array[secret]);
 if found_club.creator_id=boss or found_club.name<>'Zzqx Secret' then raise exception 'The owner was shown'; end if;
 answer:=public.club_visible_members(secret);
 if answer is distinct from '{"visible": false}'::jsonb then raise exception 'Members were shown: %',answer; end if;
 set local role authenticated;
 if exists(select 1 from public.community_group_members where group_id=secret) or exists(select 1 from public.community_groups where id=secret)
 then raise exception 'The private club can be read directly'; end if;
 reset role;

 -- It can be challenged, and only the team that is ready is shown.
 fixture:=public.arena_propose_club_match(away,secret,'Fixture','team',now()+interval '7 days',now()+interval '8 days');
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 select * into strict found_club from public.club_cards(null,array[secret]);
 if found_club.creator_id<>boss then raise exception 'The owner does not see the club'; end if;
 perform public.arena_set_match_coach(fixture,secret,mate);
 perform public.arena_respond_club_match(fixture,'accepted');
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot,response) values(fixture,secret,mate,1,'accepted');
 perform set_config('request.jwt.claim.sub',rival::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',rival,'role','authenticated')::text,true);
 select t into strict side from jsonb_array_elements(public.arena_club_match_lobby(fixture)->'teams') t where t->>'club_id'=secret::text;
 if side->>'coach' is not null or side->>'member_count' is not null or side->'lineup'<>'[]'::jsonb or side->>'members_hidden'<>'true'
 then raise exception 'The lobby told too much: %',side; end if;
 insert into public.arena_club_match_locks(match_id,club_id) values(fixture,secret);
 select t into strict side from jsonb_array_elements(public.arena_club_match_lobby(fixture)->'teams') t where t->>'club_id'=secret::text;
 if jsonb_array_length(side->'lineup')<>1 or side->>'coach' is not null then raise exception 'The ready team mismatch: %',side; end if;

 -- The club chooses to show its members. A private profile is only counted.
 update public.community_groups set members_visible=true where id=secret;
 answer:=public.club_visible_members(secret);
 if (answer->>'count')::integer<>3 or jsonb_array_length(answer->'members')<>2 or answer::text like '%'||hidden_mate::text||'%'
 then raise exception 'Visible members mismatch: %',answer; end if;
 select t into strict side from jsonb_array_elements(public.arena_club_match_lobby(fixture)->'teams') t where t->>'club_id'=secret::text;
 if side->'coach'->>'user_id' is distinct from mate::text then raise exception 'The coach is still hidden'; end if;
end $test$;
rollback;
