-- Clubs a Club likes to meet: friends and rivals. A private list for those
-- who run the Club. The other Club is never told.
create table if not exists public.community_club_circle (
  club_id uuid not null references public.community_groups(id) on delete cascade,
  other_club_id uuid not null references public.community_groups(id) on delete cascade,
  kind text not null check (kind in ('friend', 'rival')),
  created_at timestamptz not null default now(),
  primary key (club_id, other_club_id),
  check (club_id <> other_club_id)
);
create index if not exists community_club_circle_other_idx on public.community_club_circle(other_club_id);
alter table public.community_club_circle enable row level security;
-- Only through the two functions below.
revoke all on public.community_club_circle from public, anon, authenticated;

create or replace function public.club_circle(p_club uuid)
returns table(other_club_id uuid, kind text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not private.can_start_club_competition(p_club) then return; end if;
  return query
    select c.other_club_id, c.kind
    from public.community_club_circle c
    join public.community_groups g on g.id = c.other_club_id
    where c.club_id = p_club and not private.is_blocked(g.creator_id)
    order by lower(g.name), g.id;
end $$;
revoke all on function public.club_circle(uuid) from public, anon;
grant execute on function public.club_circle(uuid) to authenticated;

-- No kind takes the club off the list.
create or replace function public.set_club_circle(p_club uuid, p_other uuid, p_kind text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not coalesce(private.can_manage_community_group(p_club), false) then
    raise exception 'Only the owner and admins can change this';
  end if;
  if p_kind is null then
    delete from public.community_club_circle c where c.club_id = p_club and c.other_club_id = p_other;
    return;
  end if;
  if p_kind not in ('friend', 'rival') or p_club = p_other then raise exception 'Invalid choice'; end if;
  if not exists (select 1 from public.community_groups g
                 where g.id = p_other and not private.is_blocked(g.creator_id)) then
    raise exception 'Club unavailable';
  end if;
  perform 1 from public.community_groups g where g.id = p_club for update;
  if (select count(*) from public.community_club_circle c
      where c.club_id = p_club and c.other_club_id <> p_other) >= 40 then
    raise exception 'Too many clubs';
  end if;
  insert into public.community_club_circle(club_id, other_club_id, kind) values (p_club, p_other, p_kind)
  on conflict (club_id, other_club_id) do update set kind = excluded.kind;
end $$;
revoke all on function public.set_club_circle(uuid, uuid, text) from public, anon;
grant execute on function public.set_club_circle(uuid, uuid, text) to authenticated;
