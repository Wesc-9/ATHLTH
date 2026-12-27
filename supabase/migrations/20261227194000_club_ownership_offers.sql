-- A Club owner can offer the Club to another member. Nothing changes until that
-- member accepts, so no one ends up owning a Club they did not ask for.
-- Also closes a gap: the managers' UPDATE policy let an administrator rewrite
-- creator_id directly and so take over the Club.

create table if not exists public.community_group_owner_offers (
  group_id uuid primary key references public.community_groups(id) on delete cascade,
  from_user uuid not null references auth.users(id) on delete cascade,
  to_user uuid not null references auth.users(id) on delete cascade,
  from_stays boolean not null default false,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '14 days'),
  check (from_user <> to_user)
);
create index if not exists community_group_owner_offers_to_idx
  on public.community_group_owner_offers(to_user);
create index if not exists community_group_owner_offers_from_idx
  on public.community_group_owner_offers(from_user);

alter table public.community_group_owner_offers enable row level security;
revoke all on table public.community_group_owner_offers from anon, authenticated;
grant select on public.community_group_owner_offers to authenticated;

drop policy if exists community_group_owner_offers_parties
  on public.community_group_owner_offers;
create policy community_group_owner_offers_parties
  on public.community_group_owner_offers for select to authenticated
  using ((select auth.uid()) in (from_user, to_user));

create or replace function public.athlth_offer_club_ownership(
  p_group_id uuid,
  p_new_owner uuid,
  p_stay boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  club_name text;
  previous uuid;
begin
  if actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select g.name into club_name
    from public.community_groups g
   where g.id = p_group_id and g.creator_id = actor
     for update;
  if not found then
    raise exception 'Only the owner can hand over the Club' using errcode = '42501';
  end if;

  if p_new_owner is null or p_new_owner = actor then
    raise exception 'Choose another member as owner';
  end if;
  if not exists (
    select 1 from public.community_group_members m
     where m.group_id = p_group_id and m.user_id = p_new_owner
  ) or private.is_blocked(p_new_owner) then
    raise exception 'This member cannot receive the Club';
  end if;

  select o.to_user into previous
    from public.community_group_owner_offers o
   where o.group_id = p_group_id;

  insert into public.community_group_owner_offers(group_id, from_user, to_user, from_stays)
  values (p_group_id, actor, p_new_owner, coalesce(p_stay, false))
  on conflict (group_id) do update
    set from_user = excluded.from_user,
        to_user = excluded.to_user,
        from_stays = excluded.from_stays,
        created_at = now(),
        expires_at = now() + interval '14 days';

  -- Sending the same request again does not notify twice.
  if previous is distinct from p_new_owner then
    insert into public.social_inbox_events(
      recipient_id, actor_id, kind, title, message, entity_type, entity_id, group_id
    )
    values (
      p_new_owner, actor, 'group_update', 'Club ownership offer',
      club_name || ': open the Club to accept or decline.',
      'community_group_ownership', p_group_id, p_group_id
    );
  end if;
end;
$$;

create or replace function public.athlth_answer_club_ownership(
  p_group_id uuid,
  p_accept boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  offer public.community_group_owner_offers%rowtype;
  club_name text;
  club_owner uuid;
begin
  if actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select g.name, g.creator_id into club_name, club_owner
    from public.community_groups g
   where g.id = p_group_id
     for update;

  select o.* into offer
    from public.community_group_owner_offers o
   where o.group_id = p_group_id and o.to_user = actor
     for update;
  if not found or offer.expires_at < now() or offer.from_user is distinct from club_owner then
    raise exception 'This offer is no longer valid';
  end if;

  if coalesce(p_accept, false) then
    if not exists (
      select 1 from public.community_group_members m
       where m.group_id = p_group_id and m.user_id = actor
    ) then
      raise exception 'Only members can take over the Club';
    end if;

    update public.community_groups
       set creator_id = actor, updated_at = now()
     where id = p_group_id;
    update public.community_group_members
       set role = 'owner'
     where group_id = p_group_id and user_id = actor;

    if offer.from_stays then
      update public.community_group_members
         set role = 'admin'
       where group_id = p_group_id and user_id = offer.from_user;
    else
      delete from public.community_group_members
       where group_id = p_group_id and user_id = offer.from_user;
    end if;
  end if;

  delete from public.community_group_owner_offers where group_id = p_group_id;

  insert into public.social_inbox_events(
    recipient_id, actor_id, kind, title, message, entity_type, entity_id, group_id
  )
  values (
    offer.from_user, actor, 'group_update',
    case when p_accept then 'Club ownership accepted' else 'Club ownership declined' end,
    club_name || case when p_accept then ' has a new owner.' else ': you are still the owner.' end,
    'community_group_ownership', p_group_id, p_group_id
  );
end;
$$;

create or replace function public.athlth_cancel_club_ownership(p_group_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.community_group_owner_offers
   where group_id = p_group_id and from_user = auth.uid();
$$;

revoke all on function public.athlth_offer_club_ownership(uuid, uuid, boolean) from public, anon;
revoke all on function public.athlth_answer_club_ownership(uuid, boolean) from public, anon;
revoke all on function public.athlth_cancel_club_ownership(uuid) from public, anon;
grant execute on function public.athlth_offer_club_ownership(uuid, uuid, boolean) to authenticated;
grant execute on function public.athlth_answer_club_ownership(uuid, boolean) to authenticated;
grant execute on function public.athlth_cancel_club_ownership(uuid) to authenticated;

-- An offer lapses if the chosen member leaves or is removed.
create or replace function private.drop_club_offer_for_departed_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.community_group_owner_offers
   where group_id = old.group_id and to_user = old.user_id;
  return old;
end;
$$;

drop trigger if exists drop_club_offer_for_departed_member on public.community_group_members;
create trigger drop_club_offer_for_departed_member
after delete on public.community_group_members
for each row execute function private.drop_club_offer_for_departed_member();

-- Direct API calls may never change who owns a Club. The functions above run as
-- their definer and are therefore let through.
create or replace function private.guard_club_owner_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.creator_id is distinct from old.creator_id
     and current_user in ('authenticated', 'anon') then
    raise exception 'Only the owner can hand over the Club' using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists guard_club_owner_change on public.community_groups;
create trigger guard_club_owner_change
before update of creator_id on public.community_groups
for each row execute function private.guard_club_owner_change();
