-- One chat per shared workout: listing and workout messages end up in both
-- places once, and workout chats without a listing notify the others.
-- All fixtures and state changes are rolled back.
begin;
insert into auth.users(id) values
 ('29120200-0000-0000-0000-000000000001'), -- host
 ('29120200-0000-0000-0000-000000000002'), -- guest
 ('29120200-0000-0000-0000-000000000003'); -- outsider
insert into public.profile_follows(follower_id,following_id) values
 ('29120200-0000-0000-0000-000000000001','29120200-0000-0000-0000-000000000002'),
 ('29120200-0000-0000-0000-000000000002','29120200-0000-0000-0000-000000000001')
on conflict do nothing;
insert into public.train_together_posts
 (id,creator_id,creator_display_name,title,workout_kind,scheduled_start,broad_area,
  status,join_policy,max_guests,visibility,format)
values
 ('29120200-0000-0000-0000-000000000011','29120200-0000-0000-0000-000000000001','Host',
  'Chat run','running',now()+interval '1 day','Test area','open','open',3,'friends','partner');

set local role authenticated;
set local request.jwt.claim.sub='29120200-0000-0000-0000-000000000002';
select public.join_train_together_open('29120200-0000-0000-0000-000000000011');

-- A listing message shows up in the workout chat, once.
insert into public.train_together_post_messages(post_id,sender_id,sender_display_name,body)
values ('29120200-0000-0000-0000-000000000011','29120200-0000-0000-0000-000000000002','Guest','See you there');

do $$ declare v_session uuid; begin
 select social_workout_session_id into v_session from public.train_together_posts
   where id='29120200-0000-0000-0000-000000000011';
 if (select count(*) from public.social_workout_messages
     where session_id=v_session and body='See you there' and kind='text') <> 1
    or (select count(*) from public.train_together_post_messages
        where post_id='29120200-0000-0000-0000-000000000011') <> 1
 then raise exception 'Listing message was not relayed exactly once'; end if;

 -- And a workout message shows up in the listing chat, once.
 insert into public.social_workout_messages(session_id,sender_id,sender_display_name,kind,body)
 values (v_session,'29120200-0000-0000-0000-000000000002','Guest','reaction','🔥');
 if (select count(*) from public.train_together_post_messages
     where post_id='29120200-0000-0000-0000-000000000011' and body='🔥') <> 1
    or (select count(*) from public.social_workout_messages
        where session_id=v_session and body='🔥') <> 1
 then raise exception 'Workout message was not relayed exactly once'; end if;
end $$;

reset role;
do $$ declare v_session uuid; begin
 select social_workout_session_id into v_session from public.train_together_posts
   where id='29120200-0000-0000-0000-000000000011';
 -- The listing chat notifies; the workout copy does not notify a second time.
 if (select count(*) from public.social_inbox_events
     where recipient_id='29120200-0000-0000-0000-000000000001' and kind='train_together_chat') <> 1
    or exists (select 1 from public.social_inbox_events
               where entity_type='social_workout_session' and entity_id=v_session)
 then raise exception 'Listing workout chat notified wrongly'; end if;
 -- Without a listing the workout chat notifies on its own.
 update public.train_together_posts set social_workout_session_id=null
   where id='29120200-0000-0000-0000-000000000011';
 delete from public.social_inbox_events
   where recipient_id='29120200-0000-0000-0000-000000000001';
 perform set_config('athlth.test_session', v_session::text, true);
end $$;

set local role authenticated;
set local request.jwt.claim.sub='29120200-0000-0000-0000-000000000002';
insert into public.social_workout_messages(session_id,sender_id,sender_display_name,kind,body)
values (current_setting('athlth.test_session')::uuid,'29120200-0000-0000-0000-000000000002','Guest','text','On my way');
insert into public.social_workout_messages(session_id,sender_id,sender_display_name,kind,body)
values (current_setting('athlth.test_session')::uuid,'29120200-0000-0000-0000-000000000002','Guest','text','Two minutes');

reset role;
do $$ begin
 if (select count(*) from public.social_inbox_events
     where recipient_id='29120200-0000-0000-0000-000000000001'
       and entity_type='social_workout_session' and kind='train_together_chat') <> 1
 then raise exception 'Workout chat without a listing should notify once'; end if;
 if exists (select 1 from public.social_inbox_events
            where recipient_id in ('29120200-0000-0000-0000-000000000002','29120200-0000-0000-0000-000000000003')
              and entity_type='social_workout_session')
 then raise exception 'Sender or outsider was notified'; end if;
 if has_function_privilege('authenticated','private.relay_social_workout_message()','execute')
    or has_function_privilege('authenticated','private.relay_train_together_post_message()','execute')
 then raise exception 'Relay functions are exposed'; end if;
end $$;
select 'Shared workout chats relay once and notify once' as result;
rollback;
