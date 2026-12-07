-- Explicit, participant-scoped proposals. The recording journal is never
-- mutated by a network write. All acceptance and cancellation is server-checked.
create table public.shared_workout_actions (
 id uuid primary key,
 source_id uuid not null,
 session_id uuid references public.social_workout_sessions(id) on delete cascade,
 sender_id uuid not null references auth.users(id) on delete cascade,
 recipient_id uuid not null references auth.users(id) on delete cascade,
 kind text not null check(kind in ('sync','station','exercise','competition')),
 payload jsonb not null,
 status text not null default 'pending' check(status in ('pending','accepted','declined','cancelled')),
 created_at timestamptz not null default now(),
 responded_at timestamptz,
 check(sender_id<>recipient_id),
 check(session_id is not null or kind='competition'),
 check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=8192)
);
alter table public.shared_workout_actions enable row level security;
revoke all on public.shared_workout_actions from public,anon,authenticated;
grant select on public.shared_workout_actions to authenticated;
grant insert(id,source_id,session_id,sender_id,recipient_id,kind,payload,status) on public.shared_workout_actions to authenticated;
grant update(status) on public.shared_workout_actions to authenticated;
create index shared_actions_source_idx on public.shared_workout_actions(source_id,created_at desc);
create unique index shared_one_order_per_room on public.shared_workout_actions(session_id)
 where kind in ('sync','station') and status in ('pending','accepted');

create function private.shared_action_pair(src uuid, sid uuid, actor uuid, other uuid)
returns boolean language sql stable security definer set search_path='' as $pair$
 select actor=auth.uid() and actor<>other and not private.is_blocked(other) and (
 (sid is not null and exists(select 1 from public.social_workout_sessions s
   where s.id=sid and private.shared_workout_source(s.id)=src
   and (select count(*) from public.social_workout_participants p
        where p.session_id=s.id and p.state in ('creator','accepted'))=2
   and exists(select 1 from public.social_workout_participants p where p.session_id=s.id and p.user_id=actor and p.state in ('creator','accepted'))
   and exists(select 1 from public.social_workout_participants p where p.session_id=s.id and p.user_id=other and p.state in ('creator','accepted'))))
 or (sid is null and exists(select 1 from public.social_workout_draft_lobbies d
   where d.source_workout_id=src and d.cancelled_at is null
   and ((d.owner_id=actor and d.partner_id=other) or (d.owner_id=other and d.partner_id=actor))
   and (select case when pg_input_is_valid(m.attachment_payload,'jsonb') then m.attachment_payload::jsonb->>'decision' end
        from public.direct_messages m where m.attachment_kind='workout' and m.share_version=3
        and m.source_object_id=src and m.source_owner_id=d.owner_id
        and m.sender_id=d.partner_id and m.recipient_id=d.owner_id and m.deleted_at is null
        order by m.created_at desc,m.id desc limit 1)='accepted'))
 )
$pair$;
revoke all on function private.shared_action_pair(uuid,uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function private.shared_action_pair(uuid,uuid,uuid,uuid) to authenticated;

create policy shared_actions_read on public.shared_workout_actions for select to authenticated
 using(auth.uid() in (sender_id,recipient_id) and private.shared_action_pair(source_id,session_id,auth.uid(),
 case when auth.uid()=sender_id then recipient_id else sender_id end));
create policy shared_actions_insert on public.shared_workout_actions for insert to authenticated
 with check(sender_id=auth.uid() and status='pending' and private.shared_action_pair(source_id,session_id,sender_id,recipient_id));
create policy shared_actions_update on public.shared_workout_actions for update to authenticated
 using(auth.uid() in (sender_id,recipient_id) and private.shared_action_pair(source_id,session_id,auth.uid(),
 case when auth.uid()=sender_id then recipient_id else sender_id end))
 with check(auth.uid() in (sender_id,recipient_id) and private.shared_action_pair(source_id,session_id,auth.uid(),
 case when auth.uid()=sender_id then recipient_id else sender_id end));

create function private.guard_shared_action()
returns trigger language plpgsql security definer set search_path='' as $action$
declare actor uuid:=auth.uid(); count_order integer;
begin
 if actor is null or not private.shared_action_pair(new.source_id,new.session_id,actor,
     case when actor=new.sender_id then new.recipient_id else new.sender_id end)
 then raise exception 'Shared workout membership required' using errcode='42501'; end if;
 if tg_op='UPDATE' then
   if (to_jsonb(new)-'status'-'responded_at') is distinct from (to_jsonb(old)-'status'-'responded_at') then
     raise exception 'Request is immutable' using errcode='42501'; end if;
   if not ((old.status='pending' and new.status in ('accepted','declined') and actor=old.recipient_id)
        or (new.status='cancelled' and (old.status='pending' or (old.kind in ('sync','station') and old.status='accepted'))))
   then raise exception 'Invalid response' using errcode='42501'; end if;
   new.responded_at=clock_timestamp();
   if new.status in ('cancelled','declined') then return new; end if;
 else
   if new.sender_id<>actor or new.status<>'pending' then raise exception 'Invalid request' using errcode='42501'; end if;
   if char_length(btrim(coalesce(new.payload->>'title',''))) not between 1 and 120 then raise exception 'Invalid title'; end if;
 end if;
 if new.session_id is not null then
   if not exists(select 1 from public.social_workout_sessions s where s.id=new.session_id and s.status='active')
      or not exists(select 1 from public.social_workout_participants p where p.session_id=new.session_id and p.user_id=actor and p.workout_started_at is not null and p.workout_finished_at is null)
   then raise exception 'An active recording is required' using errcode='42501'; end if;
 end if;
 if new.kind in ('sync','station') then
   if jsonb_typeof(new.payload->'order') is distinct from 'array' then raise exception 'Invalid order'; end if;
   count_order:=jsonb_array_length(new.payload->'order');
   if count_order not between 1 and 150 or (new.kind='station' and count_order<>1)
      or exists(select 1 from jsonb_array_elements_text(new.payload->'order') v where not pg_input_is_valid(v,'uuid'))
      or count_order<>(select count(distinct v) from jsonb_array_elements_text(new.payload->'order') v)
      or not exists(select 1 from public.social_workout_participants p
        where p.session_id=new.session_id and p.user_id=case when actor=new.sender_id then new.recipient_id else new.sender_id end
        and p.workout_started_at is not null and p.workout_finished_at is null)
   then raise exception 'Both athletes must be recording and the order must be valid'; end if;
   if exists (
     select 1 from jsonb_array_elements_text(new.payload->'order') occurrence
     cross join (values(new.sender_id),(new.recipient_id)) as athletes(uid)
     where not exists (
       select 1 from public.social_workout_live_states l
       cross join lateral jsonb_array_elements(case when jsonb_typeof(l.payload->'exercises')='array'
         then l.payload->'exercises' else '[]'::jsonb end) e
       where l.session_id=new.session_id and l.user_id=athletes.uid
       and l.updated_at>=clock_timestamp()-interval '30 seconds'
       and lower(e->>'occurrenceID')=lower(occurrence)
       and exists(select 1 from jsonb_array_elements(case when jsonb_typeof(e->'sets')='array'
         then e->'sets' else '[]'::jsonb end) st where st->>'completed'='false')
     )
   ) then raise exception 'The shared exercise order is no longer available'; end if;
 elsif new.kind='exercise' then
   if not pg_input_is_valid(coalesce(new.payload->>'exerciseID',''),'uuid')
      or not pg_input_is_valid(coalesce(new.payload->>'sets',''),'integer') then raise exception 'Invalid exercise'; end if;
   if (new.payload->>'sets')::integer not between 1 and 50 then raise exception 'Invalid set count'; end if;
   if coalesce(new.payload->>'targetKind','') not in ('reps','time') then raise exception 'Invalid exercise target'; end if;
   if new.payload ? 'reps' and (not pg_input_is_valid(new.payload->>'reps','integer')
      or (new.payload->>'reps')::integer not between 1 and 10000) then raise exception 'Invalid repetitions'; end if;
   if new.payload ? 'duration' and (not pg_input_is_valid(new.payload->>'duration','integer')
      or (new.payload->>'duration')::integer not between 1 and 7200) then raise exception 'Invalid duration'; end if;
   if new.payload ? 'rest' and (not pg_input_is_valid(new.payload->>'rest','integer')
      or (new.payload->>'rest')::integer not between 0 and 3600) then raise exception 'Invalid rest'; end if;
   if new.payload ? 'warmUpSets' and (not pg_input_is_valid(new.payload->>'warmUpSets','integer')
      or (new.payload->>'warmUpSets')::integer not between 0 and (new.payload->>'sets')::integer) then raise exception 'Invalid warm-up sets'; end if;
 elsif new.kind='competition' then
   if coalesce(new.payload->>'metric','') not in ('reps','time','weight','volume','distance','precision','cooperative')
   then raise exception 'Invalid scoring metric'; end if;
   if new.payload->>'metric' in ('precision','cooperative') then
      if not pg_input_is_valid(coalesce(new.payload->>'target',''),'double precision') then raise exception 'Target required'; end if;
      if (new.payload->>'target')::double precision not between 0.01 and 1000000 then raise exception 'Invalid target'; end if;
   end if;
 end if;
 return new;
end;
$action$;
revoke all on function private.guard_shared_action() from public,anon,authenticated;
create trigger guard_shared_action before insert or update on public.shared_workout_actions
 for each row execute function private.guard_shared_action();

-- Results are manually confirmed, not competition evidence. Reveal both
-- only once both participants have submitted; never expose pending scores.
create table public.shared_workout_mini_scores (
 action_id uuid not null references public.shared_workout_actions(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 value double precision not null check(value between 0 and 1000000),
 created_at timestamptz not null default now(),
 primary key(action_id,user_id)
);
alter table public.shared_workout_mini_scores enable row level security;
revoke all on public.shared_workout_mini_scores from public,anon,authenticated;
grant select on public.shared_workout_mini_scores to authenticated;
grant insert(action_id,user_id,value) on public.shared_workout_mini_scores to authenticated;
create function private.mini_score_visible(aid uuid, actor uuid, owner uuid)
returns boolean language sql stable security definer set search_path='' as $score$
 select actor=auth.uid() and exists(select 1 from public.shared_workout_actions a
 where a.id=aid and a.kind='competition' and a.status='accepted' and actor in (a.sender_id,a.recipient_id)
 and private.shared_action_pair(a.source_id,a.session_id,actor,case when actor=a.sender_id then a.recipient_id else a.sender_id end)
 and (owner=actor or (select count(*) from public.shared_workout_mini_scores sc where sc.action_id=aid)=2))
$score$;
revoke all on function private.mini_score_visible(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function private.mini_score_visible(uuid,uuid,uuid) to authenticated;
create policy mini_scores_read on public.shared_workout_mini_scores for select to authenticated
 using(private.mini_score_visible(action_id,auth.uid(),user_id));
create policy mini_scores_insert on public.shared_workout_mini_scores for insert to authenticated
 with check(user_id=auth.uid() and exists(select 1 from public.shared_workout_actions a
 where a.id=action_id and a.kind='competition' and a.status='accepted'
 and auth.uid() in (a.sender_id,a.recipient_id)
 and exists(select 1 from public.social_workout_sessions s
   join public.social_workout_participants p on p.session_id=s.id
   where (s.id=a.session_id or (a.session_id is null and public.shared_workout_consent_source(s.id)=a.source_id))
   and p.user_id=auth.uid() and p.state in ('creator','accepted') and p.workout_started_at is not null)
 and (a.payload->>'metric'<>'reps' or value=trunc(value))));
