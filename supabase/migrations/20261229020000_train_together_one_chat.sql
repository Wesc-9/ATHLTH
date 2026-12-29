-- One conversation per shared workout. A public or group workout that has a
-- listing chat gets the same messages in both places, so what was agreed
-- before the workout is visible during it and the other way round. Workout
-- chats without a listing get push notifications like the other chats.
-- Additive: policies are unchanged and earlier app versions benefit too.

create or replace function private.relay_social_workout_message()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  v_session public.social_workout_sessions%rowtype;
  v_post uuid;
  v_recipient uuid;
begin
  -- Copies made by the listing trigger below are already handled.
  if pg_trigger_depth() > 1 or new.kind not in ('text','reaction')
     or new.body is null or btrim(new.body) = '' then
    return new;
  end if;
  select * into v_session from public.social_workout_sessions where id = new.session_id;
  if not found then
    return new;
  end if;

  select p.id into v_post from public.train_together_posts p
  where p.social_workout_session_id = new.session_id and p.status <> 'cancelled'
    and private.can_view_train_together_circle(p.id, new.sender_id)
  order by p.created_at desc limit 1;

  if v_post is not null then
    -- The listing chat's own trigger notifies the group.
    insert into public.train_together_post_messages(post_id, sender_id, sender_display_name, body, created_at)
    values (v_post, new.sender_id, new.sender_display_name, new.body, new.created_at);
    return new;
  end if;

  for v_recipient in
    select sp.user_id from public.social_workout_participants sp
    where sp.session_id = new.session_id and sp.user_id <> new.sender_id
      and sp.state in ('creator','accepted')
  loop
    if private.is_blocked(v_recipient) then
      continue;
    end if;
    -- Collapse rapid consecutive messages to avoid notification flooding.
    if exists (
      select 1 from public.social_inbox_events e
      where e.recipient_id = v_recipient and e.kind = 'train_together_chat'
        and e.entity_id = new.session_id and e.read_at is null
        and e.created_at > now() - interval '3 minutes'
    ) then
      continue;
    end if;
    insert into public.social_inbox_events(recipient_id, actor_id, kind, title, message, entity_type, entity_id)
    values (v_recipient, new.sender_id, 'train_together_chat', 'New workout group message',
            'New message in ' || left(v_session.title, 100), 'social_workout_session', new.session_id);
  end loop;
  return new;
end;
$$;
revoke all on function private.relay_social_workout_message() from public, anon, authenticated;

drop trigger if exists relay_social_workout_message on public.social_workout_messages;
create trigger relay_social_workout_message
after insert on public.social_workout_messages
for each row execute function private.relay_social_workout_message();

create or replace function private.relay_train_together_post_message()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  v_session uuid;
begin
  if pg_trigger_depth() > 1 then
    return new;
  end if;
  select p.social_workout_session_id into v_session
  from public.train_together_posts p
  where p.id = new.post_id
    and exists (
      select 1 from public.social_workout_participants sp
      where sp.session_id = p.social_workout_session_id and sp.user_id = new.sender_id
        and sp.state in ('creator','accepted'));
  if v_session is null then
    return new;
  end if;
  insert into public.social_workout_messages(session_id, sender_id, sender_display_name, kind, body, created_at)
  values (v_session, new.sender_id, new.sender_display_name,
          case when new.body in ('👊','🔥','👏','💪') then 'reaction' else 'text' end,
          new.body, new.created_at);
  return new;
end;
$$;
revoke all on function private.relay_train_together_post_message() from public, anon, authenticated;

drop trigger if exists relay_train_together_post_message on public.train_together_post_messages;
create trigger relay_train_together_post_message
after insert on public.train_together_post_messages
for each row execute function private.relay_train_together_post_message();
