-- Owners, admins and active coaches can start a competition for their Club.
-- Answering for the Club, and everything else about it, stays as it was.
create or replace function private.can_start_club_competition(p_club uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and (
    coalesce(private.can_manage_community_group(p_club), false)
    or exists (
      select 1 from public.community_group_captains c
      join public.community_group_members m on m.group_id = c.group_id and m.user_id = c.user_id
      where c.group_id = p_club and c.user_id = auth.uid()
        and c.starts_at <= now() and (c.ends_at is null or c.ends_at > now())));
$$;
revoke all on function private.can_start_club_competition(uuid) from public, anon, authenticated;

-- Only the line that decides who may start is changed in each function.
do $patch$
declare
  change record;
  body text;
begin
  for change in
    select * from (values
      ('public.arena_propose_club_match(uuid,uuid,text,text,timestamptz,timestamptz)',
       'private.can_manage_community_group(p_challenger)', 'private.can_start_club_competition(p_challenger)'),
      ('public.arena_propose_club_series(text,jsonb)',
       'private.can_manage_community_group(home)', 'private.can_start_club_competition(home)'),
      -- Withdrawing an unanswered challenge.
      ('public.arena_respond_club_match(uuid,text)',
       'private.can_manage_community_group(v_row.challenger_club_id)', 'private.can_start_club_competition(v_row.challenger_club_id)'),
      -- The one who sent the challenge chose the coach in it.
      ('public.arena_set_match_coach(uuid,uuid,uuid)',
       'or not coalesce(private.can_manage_community_group(p_club), false) then',
       'or not (coalesce(private.can_manage_community_group(p_club), false)
             or (v.status = ''pending'' and v.created_by = auth.uid() and p_club = v.challenger_club_id
                 and private.can_start_club_competition(p_club))) then')
    ) as t(signature, old_text, new_text)
  loop
    body := pg_get_functiondef(change.signature::regprocedure);
    if (length(body) - length(replace(body, change.old_text, ''))) <> length(change.old_text) then
      raise exception 'Unexpected definition of %', change.signature;
    end if;
    execute replace(body, change.old_text, change.new_text);
  end loop;

  body := pg_get_functiondef('public.athlth_tournament_create(text,text,uuid,uuid,integer,integer,uuid[],text[])'::regprocedure);
  if body !~ 'select exists\(\s*select 1 from public\.community_group_members m\s+where m\.group_id=p_club and m\.user_id=v_owner\s+and m\.role=''owner''\s*\) into v_club_allowed;' then
    raise exception 'Unexpected definition of athlth_tournament_create';
  end if;
  body := regexp_replace(body,
    'select exists\(\s*select 1 from public\.community_group_members m\s+where m\.group_id=p_club and m\.user_id=v_owner\s+and m\.role=''owner''\s*\) into v_club_allowed;',
    'v_club_allowed := private.can_start_club_competition(p_club);');
  body := replace(body, 'Only club owners may create club tournaments', 'Only owners, admins and coaches may create club tournaments');
  execute body;
end $patch$;
