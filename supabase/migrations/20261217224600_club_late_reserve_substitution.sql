-- Explicit reserve consent; a late swap is atomic and only affects one exercise.
create table public.arena_club_reserve_consents (
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 club_id uuid not null references public.community_groups(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 primary key(match_id,user_id)
);
alter table public.arena_club_reserve_consents enable row level security;
revoke all on public.arena_club_reserve_consents from public,anon,authenticated;
grant select on public.arena_club_reserve_consents to authenticated;
create policy club_reserve_consent_read on public.arena_club_reserve_consents for select to authenticated using(
 user_id=(select auth.uid()) or private.can_manage_community_group(club_id)
 or exists(select 1 from public.community_group_captains c join public.community_group_members m
  on m.group_id=c.group_id and m.user_id=c.user_id
 where c.group_id=arena_club_reserve_consents.club_id and c.user_id=(select auth.uid())
 and c.starts_at<=now() and (c.ends_at is null or c.ends_at>now())
 and (c.exercise_id is null or c.exercise_id=(select p.exercise_id from public.arena_club_match_proposals p where p.id=arena_club_reserve_consents.match_id))));
create function public.arena_set_club_reserve_consent(p_match uuid,p_club uuid,p_consent boolean)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or p_consent is null or v.status<>'accepted' or v.schedule_state='cancelled' or now()>=v.starts_at
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=auth.uid())
 or not exists(select 1 from private.arena_club_representation a where a.scope_id=coalesce(v.series_id,v.id) and a.user_id=auth.uid() and a.club_id=p_club)
 then raise exception 'Choose representation before reserve consent'; end if;
 if p_consent then
  insert into public.arena_club_reserve_consents(match_id,club_id,user_id) values(p_match,p_club,auth.uid()) on conflict(match_id,user_id) do nothing;
 else delete from public.arena_club_reserve_consents r where r.match_id=p_match and r.club_id=p_club and r.user_id=auth.uid(); end if;
end $$;

create table private.arena_club_swap_permits (
 xid bigint not null, match_id uuid not null, club_id uuid not null,
 actor uuid not null, outgoing uuid not null, incoming uuid not null,
 primary key(xid,match_id)
);
alter table private.arena_club_swap_permits enable row level security;
revoke all on private.arena_club_swap_permits from public,anon,authenticated;

create or replace function private.arena_club_edit_deadline_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; match_uuid uuid; permitted boolean:=false;
begin
 match_uuid:=case when TG_OP='DELETE' then old.match_id else new.match_id end;
 select * into v from public.arena_club_match_proposals where id=match_uuid;
 if auth.uid() is not null and found and (v.schedule_state='cancelled' or
 now()>=case when TG_TABLE_NAME='arena_club_match_availability' then coalesce(v.registration_deadline,v.starts_at)
 else coalesce(v.lineup_deadline,v.starts_at) end) then
  if TG_TABLE_NAME='arena_club_match_roster' and v.schedule_state<>'cancelled' and now()<v.starts_at then
   if TG_OP='DELETE' then
    select exists(select 1 from private.arena_club_swap_permits x where x.xid=txid_current() and x.match_id=old.match_id and x.club_id=old.club_id and x.actor=auth.uid() and x.outgoing=old.user_id) into permitted;
   elsif TG_OP='INSERT' then
    select exists(select 1 from private.arena_club_swap_permits x where x.xid=txid_current() and x.match_id=new.match_id and x.club_id=new.club_id and x.actor=auth.uid() and x.incoming=new.user_id) into permitted;
   end if;
  end if;
  if not permitted then raise exception 'Club deadline passed'; end if;
 end if;
 if TG_OP='DELETE' then return old; else return new; end if;
end $$;

create function public.arena_substitute_club_reserve(p_match uuid,p_club uuid,p_outgoing uuid,p_incoming uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; l public.arena_club_event_links%rowtype;
 t public.athlth_tournaments%rowtype; position integer;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.status<>'accepted' or v.schedule_state='cancelled' or clock_timestamp()>=v.starts_at
 or p_club is null or p_club not in(v.challenger_club_id,v.opponent_club_id)
 or not private.arena_club_can_select(p_club,v.exercise_id)
 or p_outgoing is null or p_incoming is null or p_outgoing=p_incoming
 or not exists(select 1 from public.arena_club_match_locks k where k.match_id=v.id and k.club_id=p_club)
 or not exists(select 1 from public.arena_club_reserve_candidates r where r.match_id=v.id and r.club_id=p_club and r.user_id=p_incoming)
 or not exists(select 1 from public.arena_club_reserve_consents r where r.match_id=v.id and r.club_id=p_club and r.user_id=p_incoming)
 or not exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=p_incoming)
 or exists(select 1 from public.arena_club_match_roster r where r.match_id=v.id and r.user_id=p_incoming)
 or exists(select 1 from public.arena_club_match_captains r where r.match_id=v.id and r.club_id=p_club and r.user_id=p_outgoing)
 then raise exception 'Invalid reserve substitution; move captain role first'; end if;
 select r.slot into position from public.arena_club_match_roster r where r.match_id=v.id and r.club_id=p_club and r.user_id=p_outgoing and r.response='accepted';
 if not found then raise exception 'Starter is not confirmed'; end if;
 select * into l from public.arena_club_event_links where match_id=v.id for update;
 if found then
  select * into t from public.athlth_tournaments where id=l.tournament_id for update;
  if not found or t.status<>'inviting' or clock_timestamp()>=v.starts_at then raise exception 'Arena event has already started'; end if;
  update public.athlth_tournaments set status='cancelled',completed_at=clock_timestamp() where id=t.id;
  insert into public.athlth_tournament_audit(tournament_id,actor_id,event,info)
  values(t.id,auth.uid(),'cancelled',jsonb_build_object('reason','club_lineup_substitution','match_id',v.id));
  delete from public.arena_club_event_links where match_id=v.id;
 end if;
 if clock_timestamp()>=v.starts_at then raise exception 'Exercise has started'; end if;
 insert into private.arena_club_swap_permits values(txid_current(),v.id,p_club,auth.uid(),p_outgoing,p_incoming);
 delete from public.arena_club_match_roster where match_id=v.id and club_id=p_club and user_id=p_outgoing;
 insert into public.arena_club_match_roster(match_id,club_id,user_id,slot,response)
 values(v.id,p_club,p_incoming,position,'accepted');
 delete from private.arena_club_swap_permits where xid=txid_current() and match_id=v.id;
end $$;
revoke all on function public.arena_set_club_reserve_consent(uuid,uuid,boolean),public.arena_substitute_club_reserve(uuid,uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.arena_set_club_reserve_consent(uuid,uuid,boolean),public.arena_substitute_club_reserve(uuid,uuid,uuid,uuid) to authenticated;
