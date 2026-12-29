-- A club can have several coaches at once, each for a period. The coach chosen
-- for one match may pick the team for that match.

-- p_replaces changes a role instead of adding one more.
drop function if exists public.community_set_captain(uuid, uuid, uuid, timestamptz, timestamptz);
create function public.community_set_captain(
  p_club uuid, p_user uuid, p_exercise uuid default null, p_starts timestamptz default now(),
  p_ends timestamptz default null, p_replaces uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not coalesce(private.can_manage_community_group(p_club), false)
     or not exists (select 1 from public.community_group_members m where m.group_id = p_club and m.user_id = p_user)
     or p_starts is null or (p_ends is not null and p_ends <= p_starts)
     or (p_exercise is not null and not exists (
       select 1 from public.exercise_catalog e where e.id = p_exercise and e.is_published)) then
    raise exception 'Invalid captain assignment';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('captain:' || p_club::text, 0));
  if p_replaces is not null then
    delete from public.community_group_captains
      where id = p_replaces and group_id = p_club and user_id = p_user;
    if not found then raise exception 'The coach role has changed'; end if;
  end if;
  -- One person has the same role once at a time. Others may have it too.
  if exists (
    select 1 from public.community_group_captains c
    where c.group_id = p_club and c.user_id = p_user and c.exercise_id is not distinct from p_exercise
      and pg_catalog.tstzrange(c.starts_at, c.ends_at, '[)') && pg_catalog.tstzrange(p_starts, p_ends, '[)')) then
    raise exception 'Captain periods overlap';
  end if;
  insert into public.community_group_captains(group_id, user_id, exercise_id, starts_at, ends_at)
  values (p_club, p_user, p_exercise, p_starts, p_ends);
end $$;
revoke all on function public.community_set_captain(uuid, uuid, uuid, timestamptz, timestamptz, uuid) from public, anon;
grant execute on function public.community_set_captain(uuid, uuid, uuid, timestamptz, timestamptz, uuid) to authenticated;

create or replace function private.arena_club_can_select_match(p_match uuid, p_club uuid, p_exercise uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and (
    coalesce(private.arena_club_can_select(p_club, p_exercise), false)
    or exists (
      select 1 from public.arena_club_match_coaches c
      join public.community_group_members m on m.group_id = c.club_id and m.user_id = c.user_id
      where c.match_id = p_match and c.club_id = p_club and c.user_id = auth.uid()));
$$;
revoke all on function private.arena_club_can_select_match(uuid, uuid, uuid) from public, anon, authenticated;

do $$
declare
  target record;
  definition text;
  changed text;
  amount integer := 0;
begin
  for target in
    select p.oid from pg_catalog.pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('arena_set_club_roster', 'arena_previous_club_lineup', 'arena_set_club_reserves',
        'arena_lock_club_roster', 'arena_suggest_club_lineup', 'arena_set_match_captain',
        'arena_reopen_club_lineup', 'arena_substitute_club_reserve')
  loop
    definition := pg_catalog.pg_get_functiondef(target.oid);
    changed := replace(definition, 'private.arena_club_can_select(p_club,v.exercise_id)',
                       'private.arena_club_can_select_match(v.id,p_club,v.exercise_id)');
    if changed <> definition then
      execute changed;
      amount := amount + 1;
    end if;
  end loop;
  if amount <> 8 then raise exception 'Expected 8 functions for team selection, changed %', amount; end if;

  -- The club's coach stands in for the match coach, not for the team captain.
  definition := pg_catalog.pg_get_functiondef('public.arena_club_match_lobby(uuid)'::regprocedure);
  changed := replace(definition, $a$
    select c.user_id into coach from public.arena_club_match_coaches c
    where c.match_id = v.id and c.club_id = side;
$a$, '');
  if changed = definition then raise exception 'Unexpected lobby (coach)'; end if;
  definition := changed;
  changed := replace(definition, $a$
    if captain is null then
      captain_source := 'club';
      select c.user_id into captain from public.community_group_captains c
$a$, $b$
    coach_source := 'match';
    select c.user_id into coach from public.arena_club_match_coaches c
    join public.community_group_members m on m.group_id = c.club_id and m.user_id = c.user_id
    where c.match_id = v.id and c.club_id = side;
    if coach is null then
      coach_source := 'club';
      select c.user_id into coach from public.community_group_captains c
$b$);
  if changed = definition then raise exception 'Unexpected lobby (captain)'; end if;
  definition := changed;
  changed := replace(definition, E'  coach uuid;\n', E'  coach uuid;\n  coach_source text;\n');
  if changed = definition then raise exception 'Unexpected lobby (names)'; end if;
  definition := changed;
  changed := replace(definition, $a$'avatar_url', p.avatar_url)
        from public.profiles p where p.id = coach)$a$, $b$'avatar_url', p.avatar_url, 'source', coach_source)
        from public.profiles p where p.id = coach)$b$);
  if changed = definition then raise exception 'Unexpected lobby (source)'; end if;
  execute changed;
end $$;
