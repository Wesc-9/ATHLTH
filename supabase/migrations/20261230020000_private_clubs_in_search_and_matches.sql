-- A private Club can be found by name or place and can meet other Clubs.
-- What it contains, and who is in it, stays with its members unless the
-- Club has chosen to show its members.
alter table public.community_groups
  add column if not exists members_visible boolean not null default false;

create or replace function public.club_cards(p_query text default null, p_ids uuid[] default null)
returns setof public.community_groups
language plpgsql stable security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  term text := lower(btrim(coalesce(p_query, '')));
  club public.community_groups%rowtype;
begin
  if me is null then raise exception 'Sign in required'; end if;
  if cardinality(coalesce(p_ids, array[]::uuid[])) > 50 then raise exception 'Too many clubs'; end if;
  if char_length(term) < 2 and p_ids is null then return; end if;
  for club in
    select g.* from public.community_groups g
    where (g.id = any(p_ids) or (char_length(term) >= 2 and (
        position(term in lower(g.name)) > 0 or position(term in lower(g.location_name)) > 0
        or (g.visibility = 'public' and position(term in lower(g.summary)) > 0))))
      and not private.is_blocked(g.creator_id)
    order by position(term in lower(g.name)) = 1 desc, position(term in lower(g.name)) > 0 desc, lower(g.name), g.id
    limit 50
  loop
    if club.visibility <> 'public' and club.creator_id <> me
       and not private.is_community_group_member(club.id, me) then
      -- The owner is a member too.
      club.creator_id := '00000000-0000-0000-0000-000000000000';
      club.featured_challenge_id := null;
    end if;
    return next club;
  end loop;
end $$;
revoke all on function public.club_cards(text, uuid[]) from public, anon;
grant execute on function public.club_cards(text, uuid[]) to authenticated;

-- Profiles the viewer may not open are counted, but not named.
create or replace function public.club_visible_members(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  club public.community_groups%rowtype;
begin
  if me is null then raise exception 'Sign in required'; end if;
  select * into club from public.community_groups where id = p_club;
  if not found or private.is_blocked(club.creator_id) then raise exception 'Club unavailable'; end if;
  if not club.members_visible and not private.is_community_group_member(p_club, me) then
    return jsonb_build_object('visible', false);
  end if;
  return jsonb_build_object('visible', true,
    'count', (select count(*) from public.community_group_members m where m.group_id = p_club),
    'members', coalesce((
      select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'role', x.role) order by x.place, x.joined_at)
      from (
        select m.user_id, m.role, m.joined_at,
          case m.role when 'owner' then 0 when 'admin' then 1 when 'contributor' then 2 else 3 end as place
        from public.community_group_members m
        where m.group_id = p_club and private.can_view_social_profile(m.user_id)
        order by place, m.joined_at limit 200) x), '[]'::jsonb));
end $$;
revoke all on function public.club_visible_members(uuid) from public, anon;
grant execute on function public.club_visible_members(uuid) to authenticated;

do $patch$
declare
  body text;
  rule text := ' and visibility=''public''';
begin
  body := pg_get_functiondef('public.arena_propose_club_match(uuid,uuid,text,text,timestamptz,timestamptz)'::regprocedure);
  if length(body) - length(replace(body, rule, '')) <> 2 * length(rule) then
    raise exception 'Unexpected definition of arena_propose_club_match';
  end if;
  body := replace(replace(body, rule, ''), 'Public clubs required', 'Club unavailable');
  body := regexp_replace(body, '\s+-- Initial release is restricted to public clubs[^\n]*\n[^\n]*unrelated membership\.', '');
  execute body;

  body := pg_get_functiondef('public.arena_respond_club_match(uuid,text)'::regprocedure);
  if length(body) - length(replace(body, rule, '')) <> 2 * length(rule) then
    raise exception 'Unexpected definition of arena_respond_club_match';
  end if;
  execute replace(body, rule, '');

  -- The other side of a private Club sees the team when it is ready, and
  -- nothing about the rest of the Club.
  body := pg_get_functiondef('public.arena_club_match_lobby(uuid)'::regprocedure);
  if body !~ '\)\);\s+end loop;\s+return jsonb_build_object\(''match_id''' then
    raise exception 'Unexpected definition of arena_club_match_lobby';
  end if;
  body := regexp_replace(body, '\)\);(\s+)end loop;(\s+)return jsonb_build_object\(''match_id''', $new$));
    if not own and club.visibility <> 'public' and not club.members_visible then
      teams := (teams - (-1)) || jsonb_build_array((teams->-1)
        || jsonb_build_object('members_hidden', true, 'member_count', null, 'ready_count', null,
                              'coach', null, 'captain', null, 'bench', '[]'::jsonb)
        || case when (teams->-1->>'locked')::boolean then '{}'::jsonb
                else jsonb_build_object('lineup', '[]'::jsonb) end);
    end if;\1end loop;\2return jsonb_build_object('match_id'$new$);
  execute body;
end $patch$;
