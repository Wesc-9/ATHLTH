-- Each member chooses what a Club may notify about, and can pause it for a while.
-- One filter in front of the inbox covers every existing and future Club notice.
-- Direct mentions, changes to something you joined, and invitations always arrive.

alter table public.community_group_notification_preferences
  add column if not exists posts boolean not null default true,
  add column if not exists replies boolean not null default true,
  add column if not exists chat boolean not null default true,
  add column if not exists events boolean not null default true,
  add column if not exists challenges boolean not null default true,
  add column if not exists matches boolean not null default true,
  add column if not exists requests boolean not null default true,
  add column if not exists muted_until timestamptz;

create or replace function private.filter_club_inbox_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  quiet boolean := false;
begin
  if new.kind = 'arena_club_match' then
    -- Sent to everyone in both Clubs. Being picked for a team is personal and is
    -- never stopped. A member of both Clubs is told unless both are quiet.
    if new.title in ('Ny klubbkamp ⚔️', 'Klubbkampen er ferdig 🏁') then
      select bool_and(
        coalesce(pref.mode, 'all') = 'muted'
        or not coalesce(pref.matches, true)
        or coalesce(pref.muted_until > now(), false))
      into quiet
      from public.arena_club_match_proposals fixture
      join public.community_groups club
        on club.id in (fixture.challenger_club_id, fixture.opponent_club_id)
      left join public.community_group_notification_preferences pref
        on pref.group_id = club.id and pref.user_id = new.recipient_id
      where fixture.id = new.entity_id
        and (club.creator_id = new.recipient_id or exists (
          select 1 from public.community_group_members member
          where member.group_id = club.id and member.user_id = new.recipient_id));
    end if;
  elsif new.group_id is not null then
    select case
      when new.kind = 'group_join_request' then not pref.requests
      when new.kind = 'group_message' then
        pref.mode = 'muted' or not pref.chat or coalesce(pref.muted_until > now(), false)
      when new.kind = 'group_update' and new.entity_type = 'community_group_announcement' then
        pref.mode = 'muted' or not pref.posts or coalesce(pref.muted_until > now(), false)
      when new.kind = 'group_update' and new.entity_type = 'community_group_content_comment' then
        pref.mode = 'muted' or not pref.replies or coalesce(pref.muted_until > now(), false)
      when new.kind = 'group_event' and not exists (
        select 1 from public.community_group_event_rsvps answer
        where answer.event_id = new.entity_id and answer.user_id = new.recipient_id
          and answer.status in ('going', 'maybe', 'waitlist')) then
        pref.mode = 'muted' or not pref.events or coalesce(pref.muted_until > now(), false)
      when new.kind = 'group_challenge' and not exists (
        select 1 from public.community_group_challenge_participants entry
        where entry.challenge_id = new.entity_id and entry.user_id = new.recipient_id
          and entry.status in ('joined', 'completed')) then
        pref.mode = 'muted' or not pref.challenges or coalesce(pref.muted_until > now(), false)
      else false
    end
    into quiet
    from public.community_group_notification_preferences pref
    where pref.group_id = new.group_id and pref.user_id = new.recipient_id;
  end if;

  if coalesce(quiet, false) then
    return null;
  end if;
  return new;
exception when others then
  -- A preference must never stop the action that caused the notice.
  raise warning 'club notification filter failed: %', sqlerrm;
  return new;
end;
$function$;

revoke all on function private.filter_club_inbox_event() from public, anon, authenticated;

drop trigger if exists social_inbox_events_club_choices on public.social_inbox_events;
create trigger social_inbox_events_club_choices
before insert on public.social_inbox_events
for each row
when (new.group_id is not null or new.kind = 'arena_club_match')
execute function private.filter_club_inbox_event();

-- The person who wrote a post, session or challenge is told about answers.
create or replace function private.notify_club_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  target uuid;
  target_name text;
  author_name text;
  club_name text;
  tokens text[];
begin
  if new.content_type = 'announcement' then
    select post.author_id into target from public.community_group_announcements post
    where post.id = new.content_id and post.group_id = new.group_id;
  elsif new.content_type = 'event' then
    select session.creator_id into target from public.community_group_events session
    where session.id = new.content_id and session.group_id = new.group_id;
  elsif new.content_type = 'challenge' then
    select challenge.creator_id into target from public.community_group_challenges challenge
    where challenge.id = new.content_id and challenge.group_id = new.group_id;
  end if;

  if target is null or target = new.author_id
     or not private.is_community_group_member(new.group_id, target) then
    return new;
  end if;

  select lower(person.username::text) into target_name from public.profiles person where person.id = target;
  select array_agg(distinct hit.part[1]) into tokens
  from regexp_matches(lower(new.body), '@([a-z0-9._-]+)', 'g') as hit(part);
  tokens := coalesce(tokens, array[]::text[]);
  -- A mention already sends its own notice.
  if (target_name = any(tokens) or tokens && array['everyone', 'all', 'alle'])
     and private.mention_notifications_enabled(target) then
    return new;
  end if;

  select club.name into club_name from public.community_groups club where club.id = new.group_id;
  select coalesce(nullif(person.username::text, ''), nullif(person.display_name, ''), 'ATHLTH')
  into author_name from public.profiles person where person.id = new.author_id;

  insert into public.social_inbox_events(recipient_id, kind, title, message, entity_type, entity_id, group_id)
  values (target, 'group_update', coalesce(club_name, 'ATHLTH'),
    coalesce(author_name, 'ATHLTH') || ': ' || left(new.body, 220),
    'community_group_content_comment', new.id, new.group_id);
  return new;
exception when others then
  raise warning 'club reply notice failed: %', sqlerrm;
  return new;
end;
$function$;

revoke all on function private.notify_club_reply() from public, anon, authenticated;

drop trigger if exists community_group_content_comments_reply on public.community_group_content_comments;
create trigger community_group_content_comments_reply
after insert on public.community_group_content_comments
for each row execute function private.notify_club_reply();
