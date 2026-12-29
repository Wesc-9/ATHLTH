-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 club uuid:=gen_random_uuid(); boss uuid:=gen_random_uuid(); helper uuid:=gen_random_uuid(); mate uuid:=gen_random_uuid();
 own uuid:=gen_random_uuid(); shared uuid:=gen_random_uuid(); blocked boolean; line public.community_group_activity;
begin
 insert into auth.users(id) values(boss),(helper),(mate);
 insert into public.profiles(id) values(boss),(helper),(mate) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(club,boss,'Test Club','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(club,boss,'owner') on conflict do nothing;
 insert into public.community_group_members(group_id,user_id,role) values(club,helper,'contributor'),(club,mate,'member');

 perform set_config('request.jwt.claim.sub',boss::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',boss,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 insert into public.community_group_announcements(id,group_id,author_id,body) values(own,club,boss,'Fra meg');
 insert into public.community_group_announcements(id,group_id,author_id,body,as_club) values(shared,club,boss,'Hei @alle',true);

 perform set_config('request.jwt.claim.sub',helper::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',helper,'role','authenticated')::text,true);
 insert into public.community_group_announcements(group_id,author_id,body) values(club,helper,'Fra en bidragsyter');
 blocked:=false;
 begin insert into public.community_group_announcements(group_id,author_id,body,as_club) values(club,helper,'Som klubben',true);
 exception when insufficient_privilege then blocked:=true; end;
 if not blocked then raise exception 'A contributor wrote as the club'; end if;
 blocked:=false;
 begin insert into public.community_group_announcements(group_id,author_id,body,as_club) values(club,boss,'Som en annen',true);
 exception when insufficient_privilege then blocked:=true; end;
 if not blocked then raise exception 'Someone wrote for another person'; end if;
 execute 'reset role';

 select * into strict line from public.community_group_activity where entity_id=own;
 if line.actor_id is distinct from boss or line.headline<>'New group update' then raise exception 'A personal post lost its author'; end if;
 select * into strict line from public.community_group_activity where entity_id=shared;
 if line.actor_id is not null or line.headline<>'New club post' then raise exception 'The log names the person'; end if;
 if not exists(select 1 from public.social_inbox_events where entity_id=shared and recipient_id=mate)
 or exists(select 1 from public.social_inbox_events where entity_id=shared and recipient_id=boss)
 or exists(select 1 from public.social_inbox_events where entity_id=shared and kind='mention' and message<>'Test Club mentioned you in Test Club.')
 then raise exception 'Wrong notices for a post from the club'; end if;
end $test$;
rollback;
