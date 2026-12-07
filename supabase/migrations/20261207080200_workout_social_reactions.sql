-- Social reactions never alter the underlying training or competition evidence.
create table public.workout_social_reactions (
 scope text not null check(scope in ('shared','arena')),
 context_id uuid not null,
 target_kind text not null check(target_kind in ('set','exercise','result')),
 target_id uuid not null,
 target_user_id uuid references auth.users(id) on delete cascade,
 actor_id uuid not null references auth.users(id) on delete cascade,
 emoji text not null check(emoji in ('👍','🔥','💪','👏','😮','🏆')),
 created_at timestamptz not null default now(),
 primary key(scope,context_id,target_kind,target_id,actor_id),
 check((scope='shared' and target_kind in ('set','exercise') and target_user_id is not null and target_user_id<>actor_id)
    or (scope='arena' and target_kind='result' and target_user_id is null))
);
alter table public.workout_social_reactions enable row level security;
revoke all on public.workout_social_reactions from public,anon,authenticated;
grant select,delete on public.workout_social_reactions to authenticated;
grant insert(scope,context_id,target_kind,target_id,target_user_id,actor_id,emoji),
 update(scope,context_id,target_kind,target_id,target_user_id,actor_id,emoji)
 on public.workout_social_reactions to authenticated;

create function private.workout_reaction_can_view(p_scope text,p_context uuid,p_actor uuid,p_target uuid)
returns boolean language sql stable security definer set search_path='' as $r$
 select auth.uid() is not null
 and (auth.uid()=p_actor or not private.is_blocked(p_actor))
 and (p_target is null or auth.uid()=p_target or not private.is_blocked(p_target))
 and case p_scope
 when 'shared' then exists(select 1 from public.social_workout_participants p
 where p.session_id=p_context and p.user_id=auth.uid() and p.state in ('creator','accepted'))
 and exists(select 1 from public.social_workout_participants p
 where p.session_id=p_context and p.user_id=p_actor and p.state in ('creator','accepted'))
 and exists(select 1 from public.social_workout_participants p
 where p.session_id=p_context and p.user_id=p_target and p.state in ('creator','accepted'))
 when 'arena' then exists(select 1 from public.arena_series_members m
 where m.series_id=p_context and m.user_id=auth.uid() and m.response='accepted')
 and exists(select 1 from public.arena_series_members m
 where m.series_id=p_context and m.user_id=p_actor and m.response='accepted')
 else false end
$r$;
revoke all on function private.workout_reaction_can_view(text,uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function private.workout_reaction_can_view(text,uuid,uuid,uuid) to authenticated;
create policy reactions_read on public.workout_social_reactions for select to authenticated
 using(private.workout_reaction_can_view(scope,context_id,actor_id,target_user_id));
create policy reactions_insert on public.workout_social_reactions for insert to authenticated
 with check(actor_id=auth.uid() and private.workout_reaction_can_view(scope,context_id,actor_id,target_user_id));
create policy reactions_update on public.workout_social_reactions for update to authenticated
 using(actor_id=auth.uid()) with check(actor_id=auth.uid() and private.workout_reaction_can_view(scope,context_id,actor_id,target_user_id));
create policy reactions_delete on public.workout_social_reactions for delete to authenticated using(actor_id=auth.uid());

create function private.guard_workout_social_reaction()
returns trigger language plpgsql security definer set search_path='' as $r$
begin
 if auth.uid() is distinct from new.actor_id or not private.workout_reaction_can_view(new.scope,new.context_id,new.actor_id,new.target_user_id)
 then raise exception 'Reaction membership required' using errcode='42501'; end if;
 if tg_op='UPDATE' and (to_jsonb(old)-'emoji') is distinct from (to_jsonb(new)-'emoji') then
 raise exception 'Reaction identity is immutable' using errcode='42501'; end if;
 if new.scope='arena' then
  if not exists(select 1 from public.arena_round_results r where r.id=new.target_id and r.series_id=new.context_id and r.status='approved')
  then raise exception 'Only approved results may receive reactions'; end if;
 else
  if not exists(
   select 1 from public.social_workout_live_states l
   cross join lateral jsonb_array_elements(case when jsonb_typeof(l.payload->'exercises')='array' then l.payload->'exercises' else '[]'::jsonb end) e
   where l.session_id=new.context_id and l.user_id=new.target_user_id
   and case new.target_kind
   when 'exercise' then lower(e->>'localExerciseID')=new.target_id::text
     and jsonb_typeof(e->'sets')='array' and jsonb_array_length(e->'sets')>0
     and not exists(select 1 from jsonb_array_elements(e->'sets') st where coalesce(st->>'completed','false')<>'true')
   when 'set' then exists(select 1 from jsonb_array_elements(case when jsonb_typeof(e->'sets')='array' then e->'sets' else '[]'::jsonb end) st
     where lower(st->>'setID')=new.target_id::text and st->>'completed'='true')
   else false end
  ) then raise exception 'Only completed sets or exercises may receive reactions'; end if;
 end if;
 return new;
end
$r$;
revoke all on function private.guard_workout_social_reaction() from public,anon,authenticated;
create trigger guard_workout_social_reaction before insert or update on public.workout_social_reactions
 for each row execute function private.guard_workout_social_reaction();
