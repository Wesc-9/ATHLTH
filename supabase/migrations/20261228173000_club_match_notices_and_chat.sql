-- ATHLTH 3.4.3: a notification when a player is picked for a club match, one
-- when the match is over, and a team chat in the match lobby.
-- Additive: released builds keep working.

-- ------------------------------------------------------- one notice per person
create table if not exists private.arena_club_match_notices (
  scope_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  notice text not null check (notice in ('lineup','result')),
  created_at timestamptz not null default now(),
  primary key (scope_id, user_id, notice)
);
alter table private.arena_club_match_notices enable row level security;
revoke all on private.arena_club_match_notices from public, anon, authenticated;

-- «fredag kl. 18:00», or «12. januar kl. 18:00» further ahead.
create or replace function private.club_notice_when(p_at timestamptz)
returns text language sql stable set search_path = '' as $$
  select case when p_at < now() + interval '6 days'
    then (array['mandag','tirsdag','onsdag','torsdag','fredag','lørdag','søndag'])
      [extract(isodow from p_at at time zone 'Europe/Oslo')::int]
    else extract(day from p_at at time zone 'Europe/Oslo')::int::text || '. ' ||
      (array['januar','februar','mars','april','mai','juni','juli','august',
             'september','oktober','november','desember'])
      [extract(month from p_at at time zone 'Europe/Oslo')::int]
    end || ' kl. ' || to_char(p_at at time zone 'Europe/Oslo', 'HH24:MI')
$$;
revoke all on function private.club_notice_when(timestamptz) from public, anon, authenticated;

-- ------------------------------------------------------------- picked to play
create or replace function private.notify_club_lineup()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v public.arena_club_match_proposals%rowtype;
  mine text;
  other text;
begin
  -- A captain who picks themselves needs no notification.
  if new.response = 'declined' or new.user_id is not distinct from auth.uid() then
    return new;
  end if;
  select * into v from public.arena_club_match_proposals where id = new.match_id;
  if not found or v.status <> 'accepted' or v.ends_at <= now()
     or coalesce(v.schedule_state, '') in ('cancelled','completed') then
    return new;
  end if;
  -- A news item must never stop the line-up from being saved.
  begin
    insert into private.arena_club_match_notices(scope_id, user_id, notice)
    values (coalesce(v.series_id, v.id), new.user_id, 'lineup')
    on conflict do nothing;
    if not found then return new; end if;

    mine := case when new.club_id = v.challenger_club_id then v.challenger_name else v.opponent_name end;
    other := case when new.club_id = v.challenger_club_id then v.opponent_name else v.challenger_name end;
    insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id)
    values (
      new.user_id,
      'arena_club_match',
      'Du er tatt ut på laget 💪',
      case when new.response = 'accepted'
        then 'Du er på laget til ' || mine || ' mot ' || other || '. Se oppstillingen i lobbyen.'
        else mine || ' har tatt deg ut mot ' || other || '. Svar innen '
          || private.club_notice_when(coalesce(v.lineup_deadline, v.starts_at)) || '.'
      end,
      'arena_club_match',
      v.id
    );
  exception when others then
    raise warning 'club line-up notice failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function private.notify_club_lineup() from public, anon, authenticated;
drop trigger if exists arena_club_lineup_notice on public.arena_club_match_roster;
create trigger arena_club_lineup_notice
  after insert or update of user_id on public.arena_club_match_roster
  for each row execute function private.notify_club_lineup();

-- ----------------------------------------------------------------- full time
create or replace function private.notify_club_result()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.schedule_state is distinct from 'completed'
     or old.schedule_state is not distinct from 'completed' then
    return new;
  end if;
  -- A news item must never stop the scheduler.
  begin
    with members as (
      select m.user_id, m.group_id as club_id from public.community_group_members m
      where m.group_id in (new.challenger_club_id, new.opponent_club_id)
      union
      select g.creator_id, g.id from public.community_groups g
      where g.id in (new.challenger_club_id, new.opponent_club_id)
    ), one_each as (
      select distinct on (user_id) user_id, club_id from members order by user_id, club_id
    ), fresh as (
      insert into private.arena_club_match_notices(scope_id, user_id, notice)
      select new.id, o.user_id, 'result' from one_each o
      on conflict do nothing
      returning user_id
    )
    insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id)
    select o.user_id, 'arena_club_match', 'Klubbkampen er ferdig 🏁',
      case when o.club_id = new.challenger_club_id
        then new.challenger_name || ' mot ' || new.opponent_name
        else new.opponent_name || ' mot ' || new.challenger_name
      end || '. Se resultatet.',
      'arena_club_match', new.id
    from one_each o join fresh f on f.user_id = o.user_id;
  exception when others then
    raise warning 'club result notice failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function private.notify_club_result() from public, anon, authenticated;
drop trigger if exists arena_club_result_notice on public.arena_club_match_proposals;
create trigger arena_club_result_notice
  after update of schedule_state on public.arena_club_match_proposals
  for each row execute function private.notify_club_result();

-- ------------------------------------------------------------ lobby team chat
-- Each club has its own room for each match. The other club never sees it.
create table if not exists public.arena_club_match_messages (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
  club_id uuid not null references public.community_groups(id) on delete cascade,
  sender_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists arena_club_match_messages_room_idx
  on public.arena_club_match_messages(match_id, club_id, created_at desc);
create index if not exists arena_club_match_messages_club_idx
  on public.arena_club_match_messages(club_id);
create index if not exists arena_club_match_messages_sender_idx
  on public.arena_club_match_messages(sender_id);
alter table public.arena_club_match_messages enable row level security;
revoke all on public.arena_club_match_messages from anon, authenticated;
grant select, delete on public.arena_club_match_messages to authenticated;
-- Time and sender come from the server.
grant insert (match_id, club_id, body) on public.arena_club_match_messages to authenticated;

drop policy if exists club_match_chat_read on public.arena_club_match_messages;
create policy club_match_chat_read on public.arena_club_match_messages
  for select to authenticated
  using (
    (private.is_community_group_member(club_id, (select auth.uid()))
     or private.can_manage_community_group(club_id))
    and not private.is_blocked(sender_id));
drop policy if exists club_match_chat_write on public.arena_club_match_messages;
create policy club_match_chat_write on public.arena_club_match_messages
  for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and (private.is_community_group_member(club_id, (select auth.uid()))
         or private.can_manage_community_group(club_id))
    and exists (select 1 from public.arena_club_match_proposals p
                where p.id = match_id and p.status in ('pending','accepted')
                  and club_id in (p.challenger_club_id, p.opponent_club_id)));
drop policy if exists club_match_chat_remove on public.arena_club_match_messages;
create policy club_match_chat_remove on public.arena_club_match_messages
  for delete to authenticated
  using (sender_id = (select auth.uid()) or private.can_manage_community_group(club_id));

drop trigger if exists club_signal_match_chat on public.arena_club_match_messages;
create trigger club_signal_match_chat
  after insert on public.arena_club_match_messages
  for each row execute function private.club_signal_emit();

-- ------------------------------------------------------- report a lobby message
alter table public.community_content_reports
  drop constraint if exists community_content_reports_target_type_check;
alter table public.community_content_reports
  add constraint community_content_reports_target_type_check
  check (target_type in ('club','post','comment','message','match_message'));

create or replace function public.athlth_report_club_content(
  p_group_id uuid,
  p_target_type text,
  p_target_id uuid,
  p_reason text,
  p_details text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  club public.community_groups%rowtype;
  member boolean;
  author uuid;
  body text;
  picture text;
  first_report boolean;
  report_id uuid;
begin
  if actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select g.* into club from public.community_groups g where g.id = p_group_id;
  if not found then
    raise exception 'This content is not available';
  end if;
  member := private.is_community_group_member(p_group_id, actor);

  if p_target_type = 'club' then
    if p_target_id <> p_group_id or not (
      member or club.visibility = 'public' or exists (
        select 1 from public.community_group_invites i
         where i.group_id = p_group_id and i.user_id = actor and i.status = 'pending')
    ) then
      raise exception 'This content is not available';
    end if;
    author := club.creator_id;
    body := club.name || coalesce(E'\n' || club.summary, '');
    picture := club.image_url;
  else
    if not member then
      raise exception 'This content is not available';
    end if;
    if p_target_type = 'post' then
      select a.author_id, a.body into author, body
        from public.community_group_announcements a
       where a.id = p_target_id and a.group_id = p_group_id;
    elsif p_target_type = 'comment' then
      select c.author_id, c.body into author, body
        from public.community_group_content_comments c
       where c.id = p_target_id and c.group_id = p_group_id;
    elsif p_target_type = 'message' then
      select m.sender_id, m.body, m.image_url into author, body, picture
        from public.community_group_messages m
       where m.id = p_target_id and m.group_id = p_group_id and m.deleted_at is null;
    elsif p_target_type = 'match_message' then
      select m.sender_id, m.body into author, body
        from public.arena_club_match_messages m
       where m.id = p_target_id and m.club_id = p_group_id;
    else
      raise exception 'This content is not available';
    end if;
    if author is null then
      raise exception 'This content is not available';
    end if;
  end if;

  if author = actor then
    raise exception 'You cannot report your own content';
  end if;
  if (select count(*) from public.community_content_reports r
       where r.reporter_id = actor and r.created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many reports today';
  end if;

  first_report := not exists (
    select 1 from public.community_content_reports r
     where r.target_type = p_target_type and r.target_id = p_target_id and r.status = 'new');

  insert into public.community_content_reports(
    reporter_id, group_id, target_type, target_id, target_user_id,
    reason, details, club_name, snapshot, image_url
  )
  values (
    actor, p_group_id, p_target_type, p_target_id, author,
    p_reason, nullif(left(btrim(coalesce(p_details, '')), 1000), ''),
    club.name, left(coalesce(body, ''), 2000), picture
  )
  on conflict (reporter_id, target_type, target_id) do nothing
  returning id into report_id;

  -- One notification per reported item, not one per reporter.
  if report_id is not null and first_report then
    insert into public.social_inbox_events(
      recipient_id, actor_id, kind, title, message, entity_type, entity_id, group_id
    )
    select ar.user_id, actor, 'group_update', 'Content report',
           club.name || ': review it in the admin centre.',
           'community_content_report', report_id, p_group_id
      from public.account_roles ar
     where ar.role in ('admin','owner') and ar.user_id <> actor;
  end if;
end;
$$;

create or replace function public.athlth_admin_resolve_content_report(
  p_report_id uuid,
  p_remove boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  report public.community_content_reports%rowtype;
begin
  if not private.is_app_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  select r.* into report from public.community_content_reports r
   where r.id = p_report_id for update;
  if not found then
    raise exception 'Report not found';
  end if;

  if coalesce(p_remove, false) then
    if report.target_type = 'post' then
      delete from public.community_group_announcements a where a.id = report.target_id;
    elsif report.target_type = 'comment' then
      delete from public.community_group_content_comments c where c.id = report.target_id;
    elsif report.target_type = 'message' then
      delete from public.community_group_messages m where m.id = report.target_id;
    elsif report.target_type = 'match_message' then
      delete from public.arena_club_match_messages m where m.id = report.target_id;
    else
      -- A Club is hidden rather than deleted, so members keep their history.
      update public.community_groups g set visibility = 'private', updated_at = now()
       where g.id = report.target_id;
    end if;
  end if;

  update public.community_content_reports r
     set status = case when coalesce(p_remove, false) then 'removed' else 'dismissed' end,
         resolved_at = now(), resolved_by = auth.uid()
   where r.target_type = report.target_type and r.target_id = report.target_id
     and r.status = 'new';
end;
$$;

revoke all on function public.athlth_report_club_content(uuid, text, uuid, text, text) from public, anon;
revoke all on function public.athlth_admin_resolve_content_report(uuid, boolean) from public, anon;
grant execute on function public.athlth_report_club_content(uuid, text, uuid, text, text) to authenticated;
grant execute on function public.athlth_admin_resolve_content_report(uuid, boolean) to authenticated;
