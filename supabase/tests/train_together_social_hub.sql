-- Audience, ready list, invitations, group events and weekly series.
-- All fixtures and state changes are rolled back.
begin;
insert into auth.users(id) values
 ('16600000-0000-0000-0000-000000000001'), -- host
 ('16600000-0000-0000-0000-000000000002'), -- friend of the host
 ('16600000-0000-0000-0000-000000000003'), -- stranger
 ('16600000-0000-0000-0000-000000000004'); -- club mate, not a friend
insert into public.profile_follows(follower_id,following_id) values
 ('16600000-0000-0000-0000-000000000001','16600000-0000-0000-0000-000000000002'),
 ('16600000-0000-0000-0000-000000000002','16600000-0000-0000-0000-000000000001')
on conflict do nothing;
insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
values ('16600000-0000-0000-0000-0000000000c1','16600000-0000-0000-0000-000000000001',
        'Social hub club','','','public','open',true);
insert into public.community_group_members(group_id,user_id,role) values
 ('16600000-0000-0000-0000-0000000000c1','16600000-0000-0000-0000-000000000001','owner'),
 ('16600000-0000-0000-0000-0000000000c1','16600000-0000-0000-0000-000000000004','member')
on conflict do nothing;

insert into public.train_together_posts
 (id,creator_id,creator_display_name,title,workout_kind,scheduled_start,broad_area,
  status,join_policy,max_guests,visibility,audience_group_id,format,pace_groups)
values
 ('16600000-0000-0000-0000-000000000011','16600000-0000-0000-0000-000000000001','Host',
  'Friends only','running',now()+interval '1 day','Test area','open','open',3,'friends',null,'partner',null),
 ('16600000-0000-0000-0000-000000000012','16600000-0000-0000-0000-000000000001','Host',
  'Club only','running',now()+interval '1 day','Test area','open','open',3,'club',
  '16600000-0000-0000-0000-0000000000c1','group',null),
 ('16600000-0000-0000-0000-000000000013','16600000-0000-0000-0000-000000000001','Host',
  'Open event','running',now()+interval '1 day','Test area','open','open',60,'public',null,'event',
  '[{"id":"a","label":"A","pace":"5:00"}]');

do $$ declare accepted boolean := false; begin
 begin
  insert into public.train_together_posts
   (creator_id,creator_display_name,title,workout_kind,scheduled_start,broad_area,max_guests,format)
  values ('16600000-0000-0000-0000-000000000001','Host','Too big','running',
          now()+interval '1 day','Test area',20,'group');
  accepted := true;
 exception when check_violation then null;
 end;
 if accepted then raise exception 'A non-event exceeded the lobby size'; end if;
 if has_function_privilege('anon','private.can_discover_train_together(uuid,text,uuid)','execute')
    or has_table_privilege('anon','public.train_together_ready','select')
    or has_table_privilege('authenticated','public.train_together_invites','insert')
    or has_table_privilege('authenticated','public.train_together_interest','insert')
 then raise exception 'Social hub privileges are too broad'; end if;
end $$;

set local role authenticated;

-- Audience -------------------------------------------------------------
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000002';
do $$ begin
 if (select count(*) from public.train_together_posts
     where creator_id='16600000-0000-0000-0000-000000000001') <> 2
 then raise exception 'Friend should see friends-only and public'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000004';
do $$ begin
 if (select count(*) from public.train_together_posts
     where creator_id='16600000-0000-0000-0000-000000000001') <> 2
    or exists (select 1 from public.train_together_posts
               where id='16600000-0000-0000-0000-000000000011')
 then raise exception 'Club mate should see club and public only'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000003';
do $$ declare joined boolean := false; begin
 if (select count(*) from public.train_together_posts
     where creator_id='16600000-0000-0000-0000-000000000001') <> 1
 then raise exception 'Stranger should see public only'; end if;
 begin
  perform public.join_train_together_open('16600000-0000-0000-0000-000000000011');
  joined := true;
 exception when raise_exception then null;
 end;
 if joined then raise exception 'Stranger joined a friends-only workout'; end if;
end $$;

-- Group events have no shared lobby ------------------------------------
do $$ declare v_session uuid; begin
 -- Call first: a query in the same expression would not see the new count.
 v_session := public.join_train_together_open('16600000-0000-0000-0000-000000000013');
 if v_session is not null
    or (select accepted_guests from public.train_together_posts
        where id='16600000-0000-0000-0000-000000000013') <> 1
 then raise exception 'Event join failed'; end if;
 perform public.set_train_together_pace_group('16600000-0000-0000-0000-000000000013','a');
 if (select (r.pace_counts ->> 'a')::integer from public.train_together_roster(
       array['16600000-0000-0000-0000-000000000013']::uuid[]) r) <> 1
 then raise exception 'Pace group not counted'; end if;
 perform public.leave_train_together('16600000-0000-0000-0000-000000000013');
 if (select accepted_guests from public.train_together_posts
     where id='16600000-0000-0000-0000-000000000013') <> 0
 then raise exception 'Leaving an event did not free the spot'; end if;
 perform public.set_train_together_maybe('16600000-0000-0000-0000-000000000013', true);
 if (select r.maybe_count from public.train_together_roster(
       array['16600000-0000-0000-0000-000000000013']::uuid[]) r) <> 1
 then raise exception 'Maybe not counted'; end if;
 if exists (select 1 from public.train_together_roster(
       array['16600000-0000-0000-0000-000000000011']::uuid[]))
 then raise exception 'Roster leaked a hidden workout'; end if;
end $$;

-- Ready list -----------------------------------------------------------
do $$ declare saved boolean := false; begin
 begin
  insert into public.train_together_ready(user_id,sports,starts_at,ends_at,area,audience)
  values (auth.uid(), array['running'], now(), now()+interval '6 hours','Test area','public');
  saved := true;
 exception when check_violation then null;
 end;
 if saved then raise exception 'Public ready without 18+ confirmation'; end if;
end $$;
insert into public.train_together_ready(user_id,sports,starts_at,ends_at,area,note,audience,adult_confirmed)
values (auth.uid(), array['running'], now(), now()+interval '2 days','Test area','Private words','public',true);
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000004';
insert into public.train_together_ready(user_id,sports,starts_at,ends_at,area,audience)
values (auth.uid(), array['strength'], now(), now()+interval '2 days','Test area','friends');

set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000001';
do $$ begin
 if (select count(*) from public.list_train_together_ready()
     where user_id::text like '16600000%') <> 1
    or exists (select 1 from public.list_train_together_ready()
               where user_id='16600000-0000-0000-0000-000000000003'
                 and (note is not null or relation <> 'public'))
    or exists (select 1 from public.train_together_ready where user_id <> auth.uid())
 then raise exception 'Ready list privacy is wrong'; end if;
end $$;

-- Invitations ----------------------------------------------------------
select public.send_train_together_invite(
 '16600000-0000-0000-0000-000000000011','16600000-0000-0000-0000-000000000003','Free text');
select public.send_train_together_invite(
 '16600000-0000-0000-0000-000000000011','16600000-0000-0000-0000-000000000002','See you');
do $$ begin
 if (select message from public.train_together_invites
     where recipient_id='16600000-0000-0000-0000-000000000003') is not null
    or (select message from public.train_together_invites
        where recipient_id='16600000-0000-0000-0000-000000000002') <> 'See you'
 then raise exception 'Invitation message rule is wrong'; end if;
end $$;

set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000003';
do $$ declare invite uuid; begin
 select id into invite from public.train_together_invites where recipient_id=auth.uid();
 if not exists (select 1 from public.train_together_posts
                where id='16600000-0000-0000-0000-000000000011')
 then raise exception 'Invitee cannot read the workout'; end if;
 perform public.respond_train_together_invite(invite,'decline');
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000001';
do $$ begin
 if exists (select 1 from public.train_together_invites
            where recipient_id='16600000-0000-0000-0000-000000000003')
    or exists (select 1 from public.social_inbox_events
               where actor_id='16600000-0000-0000-0000-000000000003'
                 and recipient_id=auth.uid() and title ilike '%declin%')
 then raise exception 'The host was told about a declined invitation'; end if;
end $$;

set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000002';
do $$ declare invite uuid; v_session uuid; begin
 select id into invite from public.train_together_invites where recipient_id=auth.uid();
 v_session := public.respond_train_together_invite(invite,'accept');
 if v_session is null
    or (select count(*) from public.social_workout_participants
        where session_id=v_session and state in ('creator','accepted')) <> 2
    or (select accepted_guests from public.train_together_posts
        where id='16600000-0000-0000-0000-000000000011') <> 1
 then raise exception 'Accepting an invitation failed'; end if;
 perform public.leave_train_together('16600000-0000-0000-0000-000000000011');
 if (select accepted_guests from public.train_together_posts
     where id='16600000-0000-0000-0000-000000000011') <> 0
 then raise exception 'Leaving did not free the spot'; end if;
 -- Ask to come back; the host accepts again.
 perform public.request_train_together_join('16600000-0000-0000-0000-000000000011', null);
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000001';
do $$ begin
 perform public.respond_train_together_request(
   (select id from public.train_together_requests
     where post_id='16600000-0000-0000-0000-000000000011'
       and requester_id='16600000-0000-0000-0000-000000000002'), 'accept');
 if (select accepted_guests from public.train_together_posts
     where id='16600000-0000-0000-0000-000000000011') <> 1
 then raise exception 'Host could not accept a returning athlete'; end if;
end $$;

-- Weekly series ----------------------------------------------------------
reset role;
insert into public.train_together_posts
 (id,creator_id,creator_display_name,title,workout_kind,scheduled_start,created_at,
  broad_area,status,max_guests,repeat_weekly,series_id)
values ('16600000-0000-0000-0000-000000000014','16600000-0000-0000-0000-000000000001','Host',
  'Weekly run','running',now()-interval '1 hour',now()-interval '2 hours','Test area','open',3,
  true,'16600000-0000-0000-0000-000000000014');
select private.roll_train_together_series();
select private.roll_train_together_series();
do $$ begin
 if (select count(*) from public.train_together_posts
     where series_id='16600000-0000-0000-0000-000000000014'
       and scheduled_start > now() + interval '6 days') <> 1
 then raise exception 'Weekly series did not create exactly one next workout'; end if;
end $$;

-- Extras: 18+, friends of friends, waitlist, habits and partners ----------
insert into auth.users(id) values
 ('16600000-0000-0000-0000-000000000005'); -- friend of the friend
insert into public.profile_follows(follower_id,following_id) values
 ('16600000-0000-0000-0000-000000000002','16600000-0000-0000-0000-000000000005'),
 ('16600000-0000-0000-0000-000000000005','16600000-0000-0000-0000-000000000002')
on conflict do nothing;
insert into public.train_together_posts
 (id,creator_id,creator_display_name,title,workout_kind,scheduled_start,broad_area,
  status,join_policy,max_guests,visibility)
values ('16600000-0000-0000-0000-000000000015','16600000-0000-0000-0000-000000000001','Host',
  'Extended','running',now()+interval '1 day','Test area','open','open',1,'extended');
set local role authenticated;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000001';
do $$ declare published boolean := false; begin
 begin
  perform public.publish_train_together_post(jsonb_build_object(
   'id','16600000-0000-0000-0000-000000000016','creator_id','16600000-0000-0000-0000-000000000001',
   'creator_display_name','Host','title','Open','workout_kind','running',
   'scheduled_start',now()+interval '1 day','broad_area','Test area','max_guests',2,
   'visibility','public'));
  published := true;
 exception when raise_exception then null;
 end;
 if published then raise exception 'Public workout published without 18+ confirmation'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000003';
do $$ begin
 if exists (select 1 from public.train_together_posts
            where id='16600000-0000-0000-0000-000000000015')
 then raise exception 'Stranger saw a friends-of-friends workout'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000005';
do $$ begin
 if not exists (select 1 from public.train_together_posts
                where id='16600000-0000-0000-0000-000000000015')
 then raise exception 'Friend of a friend cannot see the workout'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000002';
select public.join_train_together_open('16600000-0000-0000-0000-000000000015');
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000005';
select public.set_train_together_waitlist('16600000-0000-0000-0000-000000000015', true);
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000002';
select public.leave_train_together('16600000-0000-0000-0000-000000000015');
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000005';
do $$ begin
 if not exists (select 1 from public.social_inbox_events
                where recipient_id=auth.uid() and kind='train_together_spot')
 then raise exception 'Waitlist was not told about the free spot'; end if;
 if (select waiting from public.train_together_waitlist_counts(
       array['16600000-0000-0000-0000-000000000015']::uuid[])) <> 1
 then raise exception 'Waitlist count is wrong'; end if;
 perform public.join_train_together_open('16600000-0000-0000-0000-000000000015');
 if exists (select 1 from public.train_together_waitlist where user_id=auth.uid())
 then raise exception 'Joining did not leave the waitlist'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000002';
insert into public.train_together_habits(user_id,sports,days,dayparts,area)
values (auth.uid(), array['running'], array[2,4]::smallint[], array['evening'], 'Test area');
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000003';
do $$ begin
 if exists (select 1 from public.list_train_together_habits()
            where user_id::text like '16600000%')
    or exists (select 1 from public.train_together_habits)
 then raise exception 'Habits leaked to a stranger'; end if;
end $$;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000001';
do $$ begin
 if (select count(*) from public.list_train_together_habits()
     where user_id='16600000-0000-0000-0000-000000000002') <> 1
 then raise exception 'Friend cannot see habits'; end if;
end $$;
reset role;
update public.train_together_posts
set created_at = now() - interval '2 hours', scheduled_start = now() - interval '1 hour'
where id='16600000-0000-0000-0000-000000000015';
set local role authenticated;
set local request.jwt.claim.sub='16600000-0000-0000-0000-000000000005';
do $$ begin
 if not exists (select 1 from public.list_train_together_partners()
                where user_id='16600000-0000-0000-0000-000000000001'
                  and workouts = 1 and week_streak = 1)
 then raise exception 'Training partner was not counted'; end if;
end $$;
reset role;
select 'Train Together social hub regressions passed' as result;
rollback;
