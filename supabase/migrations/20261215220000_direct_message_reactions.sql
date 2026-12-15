-- One current reaction per athlete and message. No direct client writes.
create table private.athlth_direct_message_reactions (
    message_id uuid not null references public.direct_messages(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    emoji text not null check (emoji in ('❤️','👍','💪','🔥','😂','👏')),
    primary key(message_id,user_id)
);
alter table private.athlth_direct_message_reactions enable row level security;
revoke all on private.athlth_direct_message_reactions from public,anon,authenticated;
create index athlth_direct_message_reactions_user_idx on private.athlth_direct_message_reactions(user_id);

-- Called from the existing security-invoker message view. Verify the
-- authenticated participant and block status even when called directly.
create function private.athlth_visible_direct_reactions(p_message_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('user_id',r.user_id,'emoji',r.emoji) order by r.user_id),'[]'::jsonb)
 from private.athlth_direct_message_reactions r
 join public.direct_messages m on m.id=r.message_id
 join public.direct_conversations c on c.id=m.conversation_id
 where r.message_id=p_message_id
   and auth.uid() in (m.sender_id,m.recipient_id)
   and c.request_status='accepted'
   and m.deleted_at is null
   and not private.is_blocked(case when auth.uid()=m.sender_id then m.recipient_id else m.sender_id end);
$$;
revoke all on function private.athlth_visible_direct_reactions(uuid) from public,anon;
grant execute on function private.athlth_visible_direct_reactions(uuid) to authenticated;

create or replace view public.athlth_direct_messages_visible with (security_invoker=true) as
 select m.id,m.conversation_id,m.sender_id,m.recipient_id,m.body,m.attachment_kind,m.attachment_title,m.attachment_subtitle,m.attachment_payload,m.share_version,m.source_object_id,m.source_owner_id,m.created_at,
 private.athlth_visible_direct_read(m.id,m.recipient_id,m.read_at) as read_at,m.deleted_at,
 private.athlth_visible_direct_reactions(m.id) as reactions
 from public.direct_messages m;

create function private.athlth_set_direct_message_reaction(p_message_id uuid,p_emoji text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid := auth.uid();
 m public.direct_messages%rowtype;
 other_user uuid;
 changed integer;
begin
 if actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
 if p_emoji is not null and p_emoji not in ('❤️','👍','💪','🔥','😂','👏') then
    raise exception 'Unsupported reaction' using errcode='22023';
 end if;
 select * into m from public.direct_messages where id=p_message_id and actor in (sender_id,recipient_id) for update;
 if not found or m.deleted_at is not null
    or not exists(select 1 from public.direct_conversations c where c.id=m.conversation_id and c.request_status='accepted')
    or not (
      (m.attachment_kind is null and coalesce(char_length(btrim(m.body)),0)>0)
      or (m.attachment_kind is not null and m.share_version=1)
      or (m.attachment_kind='workout' and m.share_version=2)
    )
 then raise exception 'Message unavailable' using errcode='42501'; end if;
 other_user := case when actor=m.sender_id then m.recipient_id else m.sender_id end;
 if private.is_blocked(other_user) or exists(
    select 1 from public.profile_social_settings s where s.user_id=other_user and s.allow_direct_messages='nobody'
 ) then raise exception 'Messaging unavailable' using errcode='42501'; end if;
 if p_emoji is null then
    delete from private.athlth_direct_message_reactions where message_id=m.id and user_id=actor;
 else
    insert into private.athlth_direct_message_reactions(message_id,user_id,emoji) values(m.id,actor,p_emoji)
    on conflict(message_id,user_id) do update set emoji=excluded.emoji
    where athlth_direct_message_reactions.emoji is distinct from excluded.emoji;
 end if;
 get diagnostics changed=row_count;
 if changed>0 then
    begin
        perform realtime.send('{}'::jsonb,'refresh','athlth-direct:' || m.sender_id::text || ':' || m.conversation_id::text,true);
        perform realtime.send('{}'::jsonb,'refresh','athlth-direct:' || m.recipient_id::text || ':' || m.conversation_id::text,true);
    exception when others then raise warning 'Direct reaction invalidation unavailable'; end;
 end if;
 return private.athlth_visible_direct_reactions(m.id);
end; $$;
revoke all on function private.athlth_set_direct_message_reaction(uuid,text) from public,anon;
grant execute on function private.athlth_set_direct_message_reaction(uuid,text) to authenticated;

create function public.athlth_set_direct_message_reaction(p_message_id uuid,p_emoji text)
returns jsonb language sql security invoker set search_path='' as $$
 select private.athlth_set_direct_message_reaction(p_message_id,p_emoji);
$$;
revoke all on function public.athlth_set_direct_message_reaction(uuid,text) from public,anon;
grant execute on function public.athlth_set_direct_message_reaction(uuid,text) to authenticated;
