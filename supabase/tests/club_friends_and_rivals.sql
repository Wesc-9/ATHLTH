-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); secret uuid:=gen_random_uuid();
 boss uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid(); rival uuid:=gen_random_uuid(); n integer; refused boolean;
begin
 if has_function_privilege('anon','public.club_circle(uuid)','execute')
 or has_function_privilege('anon','public.set_club_circle(uuid,uuid,text)','execute')
 or has_table_privilege('authenticated','public.community_club_circle','select') then raise exception 'Permission mismatch'; end if;
 insert into auth.users(id) values(boss),(mate),(rival);
 insert into public.profiles(id) values(boss),(mate),(rival) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,boss,'Zzqx Home','Test fixture','Oslo','public','open',false),(away,rival,'Zzqx Away','Test fixture','Oslo','public','open',false),
  (secret,rival,'Zzqx Secret','Test fixture','Oslo','private','approval',false);
 insert into public.community_group_members(group_id,user_id,role) values(home,boss,'owner'),(away,rival,'owner'),(secret,rival,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(home,mate,'member');

 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 perform public.set_club_circle(home,away,'friend');
 perform public.set_club_circle(home,secret,'rival');
 if (select kind from public.club_circle(home) where other_club_id=away) is distinct from 'friend' then raise exception 'Friend missing'; end if;
 -- A club is one or the other, never both.
 perform public.set_club_circle(home,away,'rival');
 select count(*) into n from public.club_circle(home) where kind='rival';
 if n<>2 then raise exception 'Kind was not changed: %',n; end if;
 refused:=false;
 begin perform public.set_club_circle(home,home,'friend'); exception when others then refused:=true; end;
 if not refused then raise exception 'A club can be its own friend'; end if;

 -- An ordinary member neither sees nor changes the list.
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 if exists(select 1 from public.club_circle(home)) then raise exception 'A member saw the list'; end if;
 refused:=false;
 begin perform public.set_club_circle(home,away,null); exception when others then refused:=true; end;
 if not refused then raise exception 'A member changed the list'; end if;

 -- A coach sees the suggestions, but does not change them.
 insert into public.community_group_captains(group_id,user_id) values(home,mate);
 select count(*) into n from public.club_circle(home);
 if n<>2 then raise exception 'The coach has no suggestions: %',n; end if;

 -- The other club is not told.
 perform set_config('request.jwt.claim.sub',rival::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',rival,'role','authenticated')::text,true);
 if exists(select 1 from public.club_circle(home)) or exists(select 1 from public.club_circle(away)) then raise exception 'The rival was told'; end if;

 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 perform public.set_club_circle(home,away,null);
 select count(*) into n from public.club_circle(home);
 if n<>1 then raise exception 'The club was not removed: %',n; end if;
end $test$;
rollback;
