-- First phase of Club vs Club. Agreements only; no score or enrollment is
-- created here. Keep existing Arena competition settlement authoritative.
create table public.arena_club_match_proposals (
  id uuid primary key default gen_random_uuid(),
  challenger_club_id uuid not null references public.community_groups(id) on delete cascade,
  opponent_club_id uuid not null references public.community_groups(id) on delete cascade,
  challenger_name text not null,
  opponent_name text not null,
  title text not null check (char_length(btrim(title)) between 3 and 80),
  format text not null check (format in ('team','league','cup')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'pending' check (status in ('pending','accepted','declined','cancelled')),
  created_by uuid references auth.users(id) on delete set null,
  responded_by uuid references auth.users(id) on delete set null,
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  check (challenger_club_id <> opponent_club_id),
  check (ends_at > starts_at and ends_at <= starts_at + interval '90 days')
);
create index arena_club_match_challenger_idx on public.arena_club_match_proposals(challenger_club_id,created_at desc);
create index arena_club_match_opponent_idx on public.arena_club_match_proposals(opponent_club_id,created_at desc);
-- Prevent simultaneous duplicate pending proposals for the same pair.
create unique index arena_club_match_pending_pair_idx on public.arena_club_match_proposals
  (least(challenger_club_id,opponent_club_id),greatest(challenger_club_id,opponent_club_id))
  where status='pending';

alter table public.arena_club_match_proposals enable row level security;
revoke all on public.arena_club_match_proposals from public,anon,authenticated;
grant select (id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,format,starts_at,ends_at,status,created_at)
  on public.arena_club_match_proposals to authenticated;
-- Only managers see unaccepted proposals; accepted proposals are visible to
-- current members of either club. No athlete identities or results are shared.
create policy arena_club_match_read on public.arena_club_match_proposals
for select to authenticated using (
  private.can_manage_community_group(challenger_club_id)
  or private.can_manage_community_group(opponent_club_id)
  or (status='accepted' and exists (
    select 1 from public.community_group_members m
    where m.user_id=(select auth.uid()) and m.group_id in (challenger_club_id,opponent_club_id)
  ))
);

create function public.arena_propose_club_match(
  p_challenger uuid,p_opponent uuid,p_title text,p_format text,
  p_starts_at timestamptz,p_ends_at timestamptz
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public,private as $$
declare
  v_actor uuid:=auth.uid(); v_id uuid; v_challenger text; v_opponent text;
begin
  if v_actor is null or p_challenger is null or p_opponent is null
     or p_challenger=p_opponent
     or not coalesce(private.can_manage_community_group(p_challenger),false) then
    raise exception 'Club administrator required';
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 3 and 80
     or p_format is null or p_format not in ('team','league','cup')
     or p_starts_at is null or p_ends_at is null or p_starts_at<=now()
     or p_starts_at>now()+interval '180 days'
     or p_ends_at<=p_starts_at or p_ends_at>p_starts_at+interval '90 days' then
    raise exception 'Invalid proposal';
  end if;
  -- Initial release is restricted to public clubs: no disclosure of a
  -- private club's identity to an unrelated membership.
  select name into v_challenger from public.community_groups where id=p_challenger and visibility='public';
  select name into v_opponent from public.community_groups where id=p_opponent and visibility='public';
  if v_challenger is null or v_opponent is null then raise exception 'Public clubs required'; end if;
  -- Serialize invitation-rate checks per originating club.
  perform pg_advisory_xact_lock(hashtextextended(p_challenger::text,0));
  if (select count(*) from public.arena_club_match_proposals
      where challenger_club_id=p_challenger and created_at>now()-interval '24 hours')>=10 then
    raise exception 'Daily proposal limit reached';
  end if;
  insert into public.arena_club_match_proposals(challenger_club_id,opponent_club_id,
    challenger_name,opponent_name,title,format,starts_at,ends_at,created_by)
  values(p_challenger,p_opponent,v_challenger,v_opponent,btrim(p_title),p_format,p_starts_at,p_ends_at,v_actor)
  returning id into v_id;
  return v_id;
end $$;

create function public.arena_respond_club_match(p_match uuid,p_decision text)
returns void language plpgsql security definer
set search_path=pg_catalog,public,private as $$
declare v_actor uuid:=auth.uid(); v_row public.arena_club_match_proposals%rowtype;
begin
  if v_actor is null or p_decision is null or p_decision not in ('accepted','declined','cancelled') then
    raise exception 'Invalid decision';
  end if;
  select * into v_row from public.arena_club_match_proposals where id=p_match for update;
  if not found or v_row.status<>'pending' then raise exception 'Proposal unavailable'; end if;
  if p_decision='cancelled' then
    if not coalesce(private.can_manage_community_group(v_row.challenger_club_id),false) then
      raise exception 'Challenger administrator required';
    end if;
  else
    if not coalesce(private.can_manage_community_group(v_row.opponent_club_id),false) then
      raise exception 'Opponent administrator required';
    end if;
    if p_decision='accepted' and (v_row.starts_at<=now()
      or not exists(select 1 from public.community_groups where id=v_row.challenger_club_id and visibility='public')
      or not exists(select 1 from public.community_groups where id=v_row.opponent_club_id and visibility='public')) then
      raise exception 'Proposal expired or club unavailable';
    end if;
  end if;
  update public.arena_club_match_proposals set status=p_decision,responded_by=v_actor,responded_at=now()
  where id=p_match;
end $$;

revoke all on function public.arena_propose_club_match(uuid,uuid,text,text,timestamptz,timestamptz),
 public.arena_respond_club_match(uuid,text) from public,anon,authenticated;
grant execute on function public.arena_propose_club_match(uuid,uuid,text,text,timestamptz,timestamptz),
 public.arena_respond_club_match(uuid,text) to authenticated;
