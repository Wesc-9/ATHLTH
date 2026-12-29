begin;
insert into auth.users (id, email) values
  ('d1000000-0000-0000-0000-000000000001', 'new-profile-a@example.test'),
  ('d1000000-0000-0000-0000-000000000002', 'new-profile-b@example.test');

do $$
begin
  if (select count(*) from public.profile_social_settings
      where user_id::text like 'd1000000-%' and profile_visibility = 'friends' and discoverable) <> 2 then
    raise exception 'A new profile must start as friends and still be searchable';
  end if;
  if (select count(*) from public.social_profile_cards
      where user_id::text like 'd1000000-%' and profile_visibility = 'friends') <> 2 then
    raise exception 'The card must say the same as the settings';
  end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- Nobody can follow a new profile without asking first.
do $$
begin
  begin
    insert into public.profile_follows (follower_id, following_id)
    values ('d1000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000001');
    raise exception 'follow was allowed';
  exception when insufficient_privilege then null;
  end;
end $$;
insert into public.friend_requests (sender_id, recipient_id)
values ('d1000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000001');

-- The owner is free to choose something else.
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
update public.profile_social_settings set profile_visibility = 'public'
where user_id = 'd1000000-0000-0000-0000-000000000001';
reset role;
do $$
begin
  if (select profile_visibility from public.social_profile_cards
      where user_id = 'd1000000-0000-0000-0000-000000000001') <> 'public' then
    raise exception 'The choice of the owner must be kept';
  end if;
end $$;
rollback;
