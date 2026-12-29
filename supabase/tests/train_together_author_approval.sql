-- Sending a shared workout approves it for the organizer. Any later change
-- clears both approvals. All fixtures and state changes are rolled back.
begin;
insert into auth.users(id) values ('29130000-0000-0000-0000-000000000001'),('29130000-0000-0000-0000-000000000002');
insert into public.profiles(id) values ('29130000-0000-0000-0000-000000000001'),('29130000-0000-0000-0000-000000000002') on conflict(id) do nothing;
insert into public.profile_follows(follower_id,following_id) values
('29130000-0000-0000-0000-000000000001','29130000-0000-0000-0000-000000000002'),
('29130000-0000-0000-0000-000000000002','29130000-0000-0000-0000-000000000001') on conflict do nothing;

set local role authenticated;
set local request.jwt.claim.sub='29130000-0000-0000-0000-000000000001';
select public.create_social_workout_draft('29130000-0000-0000-0000-000000000011',
 '29130000-0000-0000-0000-000000000002','collaborative','physical',
 '{"id":"29130000-0000-0000-0000-000000000011","kind":"running","title":"Sent"}');
do $$ begin
 if not exists(select 1 from public.social_workout_draft_lobbies
   where source_workout_id='29130000-0000-0000-0000-000000000011'
     and owner_approved_revision=1 and partner_approved_revision is null)
 then raise exception 'Organizer not approved when sending'; end if;
end $$;

set local request.jwt.claim.sub='29130000-0000-0000-0000-000000000002';
select public.approve_social_workout_draft('29130000-0000-0000-0000-000000000011',1);

set local request.jwt.claim.sub='29130000-0000-0000-0000-000000000001';
select public.update_social_workout_draft('29130000-0000-0000-0000-000000000011',1,
 '{"id":"29130000-0000-0000-0000-000000000011","kind":"running","title":"Organizer edit"}');
do $$ begin
 if not exists(select 1 from public.social_workout_draft_lobbies
   where source_workout_id='29130000-0000-0000-0000-000000000011'
     and revision=2 and owner_approved_revision is null and partner_approved_revision is null)
 then raise exception 'A change must clear both approvals'; end if;
end $$;

-- The organizer approves the change manually.
select public.approve_social_workout_draft('29130000-0000-0000-0000-000000000011',2);
do $$ begin
 if not exists(select 1 from public.social_workout_draft_lobbies
   where source_workout_id='29130000-0000-0000-0000-000000000011'
     and owner_approved_revision=2 and partner_approved_revision is null)
 then raise exception 'Manual approval lost'; end if;
end $$;
reset role;
rollback;
select 'Sending approves for the organizer; changes need approval again' as result;
