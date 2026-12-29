-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 club uuid:=gen_random_uuid(); boss uuid:=gen_random_uuid(); coach uuid:=gen_random_uuid(); former uuid:=gen_random_uuid();
 mate uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); own uuid:=gen_random_uuid(); exercise uuid:=gen_random_uuid(); item uuid; person uuid; blocked boolean;
begin
 if has_function_privilege('anon','public.community_group_share_own_content_v1(uuid,text,uuid,text,text)','execute')
 or has_table_privilege('authenticated','public.community_group_library_items','insert')
 or has_table_privilege('authenticated','public.community_group_library_items','update')
 then raise exception 'Permission mismatch'; end if;

 insert into auth.users(id) values(boss),(coach),(former),(mate),(outsider);
 insert into public.profiles(id) values(boss),(coach),(former),(mate),(outsider) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(club,boss,'Test Club','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(club,boss,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(club,coach,'member'),(club,former,'member'),(club,mate,'member');
 insert into public.community_group_captains(group_id,user_id,starts_at,ends_at)
 values(club,coach,now()-interval '1 day',null),(club,former,now()-interval '9 days',now()-interval '2 days');

 -- Members, people outside and a coach whose role has ended cannot share.
 foreach person in array array[former,mate,outsider] loop
  perform set_config('request.jwt.claim.sub',person::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',person,'role','authenticated')::text,true);
  blocked:=false;
  begin perform public.community_group_share_own_content_v1(club,'workout',own,'Intervaller','{"title":"Intervaller"}');
  exception when raise_exception then blocked:=true; end;
  if not blocked then raise exception 'Only administrators and coaches may share'; end if;
 end loop;

 -- The setting opens it for every member, but never for people outside.
 update public.community_groups set members_can_create_content=true where id=club;
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 perform public.community_group_share_own_content_v1(club,'workout',own,'Prat','{"title":"Prat"}');
 perform public.community_group_remove_library_item((select id from public.community_group_library_items where group_id=club and author_id=mate));
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',outsider,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.community_group_share_own_content_v1(club,'workout',own,'Utenfra','{"title":"Utenfra"}');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Someone outside the club added content'; end if;
 update public.community_groups set members_can_create_content=false where id=club;

 -- A coach can, and sharing it again updates the same copy.
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',coach,'role','authenticated')::text,true);
 perform public.community_group_share_own_content_v1(club,'workout',own,'Intervaller','{"title":"Intervaller"}');
 perform public.community_group_share_own_content_v1(club,'workout',own,'Intervaller 2','{"title":"Intervaller 2"}');
 if (select count(*) from public.community_group_library_items where group_id=club)<>1
 or not exists(select 1 from public.community_group_library_items where group_id=club and added_by=coach and author_id=coach
   and title='Intervaller 2' and payload='{"title":"Intervaller 2"}')
 then raise exception 'The shared copy was not updated'; end if;
 blocked:=false;
 begin perform public.community_group_share_own_content_v1(club,'workout',gen_random_uuid(),'Feil','[1]');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Invalid content was accepted'; end if;
 select id into item from public.community_group_library_items where group_id=club;
 blocked:=false;
 begin perform public.community_group_share_own_content_v1(club,'recipe',gen_random_uuid(),'Feil','{"a":1}');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'An unknown kind was accepted'; end if;
 -- All four kinds are kept apart, and older apps still understand every row.
 perform public.community_group_share_own_content_v1(club,'plan',own,'Plan','{"title":"Plan"}');
 perform public.community_group_share_own_content_v1(club,'route',own,'Rute','{"title":"Rute"}');
 perform public.community_group_share_own_content_v1(club,'exercise',exercise,'Planke','{"name":"Planke"}');
 if (select count(distinct content_kind) from public.community_group_library_items where group_id=club)<>4
 or exists(select 1 from public.community_group_library_items where group_id=club and kind not in ('plan','workout','route'))
 or (select kind from public.community_group_library_items where group_id=club and catalog_id=exercise)<>'workout'
 then raise exception 'The kinds were not stored as expected'; end if;
 delete from public.community_group_library_items where group_id=club and content_kind<>'workout';

 -- Nobody replaces the workout of someone else, not even the owner.
 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.community_group_share_own_content_v1(club,'workout',own,'Kapret','{"title":"Kapret"}');
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A shared workout was taken over'; end if;
 perform public.community_group_share_own_content_v1(club,'workout',gen_random_uuid(),'Styrke','{"title":"Styrke"}');

 -- Members read it, people outside do not.
 perform set_config('request.jwt.claim.sub',mate::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',mate,'role','authenticated')::text,true);
 set local role authenticated;
 if (select count(payload) from public.community_group_library_items where group_id=club)<>2
 then raise exception 'A member cannot read the club library'; end if;
 blocked:=false;
 begin perform public.community_group_remove_library_item(item);
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A member removed shared content'; end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',outsider,'role','authenticated')::text,true);
 if exists(select 1 from public.community_group_library_items where group_id=club)
 then raise exception 'The club library leaked'; end if;
 reset role;

 -- A coach takes back his own, but not what the owner shared.
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',coach,'role','authenticated')::text,true);
 blocked:=false;
 begin perform public.community_group_remove_library_item((select id from public.community_group_library_items where group_id=club and added_by=boss));
 exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'A coach removed the content of the owner'; end if;
 perform public.community_group_remove_library_item(item);
 if exists(select 1 from public.community_group_library_items where id=item)
 then raise exception 'The coach could not remove his own workout'; end if;
 -- A copy leaves with its author.
 delete from auth.users where id=coach;
 if exists(select 1 from public.community_group_library_items where author_id=coach)
 then raise exception 'The copy stayed after the account was deleted'; end if;
end $test$;
rollback;
