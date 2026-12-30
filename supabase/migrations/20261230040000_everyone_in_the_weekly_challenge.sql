-- Everyone in a Club takes part in its weekly challenge without signing up.
-- Someone who has left one week stays out of that week.

alter table public.community_group_members alter column auto_join_weekly set default true;
update public.community_group_members set auto_join_weekly = true where not auto_join_weekly;

-- Someone who becomes a member while a week runs, or before a planned one.
create or replace function private.join_open_weeks_automatically() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.community_group_challenge_participants(group_id, challenge_id, user_id, status)
  select c.group_id, c.id, new.user_id, 'joined' from public.community_group_challenges c
  where c.group_id = new.group_id and c.challenge_kind = 'weekly'
    and c.status not in ('cancelled', 'draft') and c.ends_at > now()
  on conflict (challenge_id, user_id) do nothing;
  return new;
end $$;
revoke all on function private.join_open_weeks_automatically() from public, anon, authenticated;
drop trigger if exists community_group_members_weekly_join on public.community_group_members;
create trigger community_group_members_weekly_join after insert on public.community_group_members
  for each row when (new.auto_join_weekly) execute function private.join_open_weeks_automatically();

-- The weeks that are open now.
insert into public.community_group_challenge_participants(group_id, challenge_id, user_id, status)
select c.group_id, c.id, m.user_id, 'joined' from public.community_group_challenges c
join public.community_group_members m on m.group_id = c.group_id
where c.challenge_kind = 'weekly' and c.status not in ('cancelled', 'draft') and c.ends_at > now()
on conflict (challenge_id, user_id) do nothing;
