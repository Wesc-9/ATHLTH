-- Sending or changing a shared workout approves it for that athlete only.
-- All fixtures and state changes are rolled back.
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
     and revision=2 and owner_approved_revision=2 and partner_approved_revision is null)
 then raise exception 'Organizer edit approval wrong'; end if;
end $$;

set local request.jwt.claim.sub='29130000-0000-0000-0000-000000000002';
select public.update_social_workout_draft('29130000-0000-0000-0000-000000000011',2,
 '{"id":"29130000-0000-0000-0000-000000000011","kind":"running","title":"Partner edit"}');
do $$ begin
 if not exists(select 1 from public.social_workout_draft_lobbies
   where source_workout_id='29130000-0000-0000-0000-000000000011'
     and revision=3 and partner_approved_revision=3 and owner_approved_revision is null)
 then raise exception 'Partner edit approval wrong'; end if;
end $$;

-- A pending date clears both; accepting it approves for the organizer.
select public.negotiate_social_workout_start('29130000-0000-0000-0000-000000000011',3,false,
 extract(epoch from (now() + interval '1 day' - timestamptz '2001-01-01 00:00:00+00')));
do $$ begin
 if not exists(select 1 from public.social_workout_draft_lobbies
   where source_workout_id='29130000-0000-0000-0000-000000000011'
     and proposed_start is not null and owner_approved_revision is null and partner_approved_revision is null)
 then raise exception 'Pending date must clear approvals'; end if;
end $$;
set local request.jwt.claim.sub='29130000-0000-0000-0000-000000000001';
select public.negotiate_social_workout_start('29130000-0000-0000-0000-000000000011',4,true,null);
do $$ begin
 if not exists(select 1 from public.social_workout_draft_lobbies
   where source_workout_id='29130000-0000-0000-0000-000000000011'
     and revision=5 and owner_approved_revision=5 and partner_approved_revision is null)
 then raise exception 'Accepted date approval wrong'; end if;
end $$;
reset role;
rollback;
select 'Authors approve what they send or change' as result;
