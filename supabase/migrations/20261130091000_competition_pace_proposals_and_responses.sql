-- Versioned group proposal. Separate from official rule versions and points.
create table public.athlth_competition_pace_proposals (
 tournament_id uuid not null references public.athlth_competition_pace_options(tournament_id) on delete cascade,
 revision integer not null check(revision>0),
 proposer_id uuid not null references auth.users(id),
 seconds_per_km double precision not null check(seconds_per_km between 60 and 3600),
 created_at timestamptz not null default now(),
 primary key(tournament_id,revision)
);
create table public.athlth_competition_pace_responses (
 tournament_id uuid not null,
 revision integer not null,
 user_id uuid not null references auth.users(id),
 decision text not null check(decision in ('accept','decline')),
 responded_at timestamptz not null default now(),
 primary key(tournament_id,revision,user_id),
 foreign key(tournament_id,revision) references public.athlth_competition_pace_proposals(tournament_id,revision) on delete cascade
);
alter table public.athlth_competition_pace_proposals enable row level security;
alter table public.athlth_competition_pace_responses enable row level security;
revoke all on public.athlth_competition_pace_proposals,public.athlth_competition_pace_responses from public,anon,authenticated;
grant select on public.athlth_competition_pace_proposals,public.athlth_competition_pace_responses to authenticated;
create policy competition_pace_proposals_members on public.athlth_competition_pace_proposals for select to authenticated using (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_pace_proposals.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited'))
);
create policy competition_pace_responses_members on public.athlth_competition_pace_responses for select to authenticated using (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_pace_responses.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited'))
);
create function private.seed_competition_pace_proposal()
returns trigger language plpgsql security definer set search_path='' as $$
declare owner_id uuid;
begin
 if new.mode<>'shared' or new.suggested_seconds is null then return new; end if;
 select t.owner_id into owner_id from public.athlth_tournaments t where t.id=new.tournament_id;
 insert into public.athlth_competition_pace_proposals(tournament_id,revision,proposer_id,seconds_per_km)
 values(new.tournament_id,1,owner_id,new.suggested_seconds);
 insert into public.athlth_competition_pace_responses(tournament_id,revision,user_id,decision)
 values(new.tournament_id,1,owner_id,'accept');
 return new;
end;
$$;
revoke all on function private.seed_competition_pace_proposal() from public,anon,authenticated;
create trigger seed_competition_pace_proposal after insert on public.athlth_competition_pace_options
for each row execute function private.seed_competition_pace_proposal();
insert into public.athlth_competition_pace_proposals(tournament_id,revision,proposer_id,seconds_per_km)
select o.tournament_id,1,t.owner_id,o.suggested_seconds from public.athlth_competition_pace_options o
join public.athlth_tournaments t on t.id=o.tournament_id where o.mode='shared' and o.suggested_seconds is not null;
insert into public.athlth_competition_pace_responses(tournament_id,revision,user_id,decision)
select tournament_id,revision,proposer_id,'accept' from public.athlth_competition_pace_proposals;
create function private.respond_competition_pace(p_tournament_id uuid,p_expected_revision integer,p_action text,p_seconds double precision)
returns void language plpgsql security definer set search_path='' as $$
declare
 caller uuid:=auth.uid();
 t public.athlth_tournaments%rowtype;
 previous public.athlth_competition_pace_proposals%rowtype;
begin
 if caller is null then raise exception 'Sign in required' using errcode='42501'; end if;
 select * into t from public.athlth_tournaments where id=p_tournament_id for update;
 if not found or t.status<>'inviting' or not exists(
  select 1 from public.athlth_tournament_entries e where e.tournament_id=t.id and e.user_id=caller and e.removed_at is null and e.response in ('accepted','invited')
 ) or not exists(select 1 from public.athlth_competition_pace_options o where o.tournament_id=t.id and o.mode='shared')
 then raise exception 'Shared pace unavailable' using errcode='42501'; end if;
 select * into previous from public.athlth_competition_pace_proposals where tournament_id=t.id order by revision desc limit 1;
 if p_expected_revision is distinct from coalesce(previous.revision,0) then raise exception 'Pace proposal changed; refresh first' using errcode='40001'; end if;
 if p_action='propose' then
   if p_seconds is null or not (p_seconds between 60 and 3600) then raise exception 'Invalid pace'; end if;
   insert into public.athlth_competition_pace_proposals(tournament_id,revision,proposer_id,seconds_per_km)
   values(t.id,coalesce(previous.revision,0)+1,caller,p_seconds) returning * into previous;
   p_action:='accept';
 elsif p_action not in ('accept','decline') or p_action is null or previous.revision is null then
   raise exception 'Invalid pace response';
 end if;
 insert into public.athlth_competition_pace_responses(tournament_id,revision,user_id,decision)
 values(t.id,previous.revision,caller,p_action)
 on conflict(tournament_id,revision,user_id) do update set decision=excluded.decision,responded_at=now();
 if p_action='accept' then
   insert into public.athlth_competition_pace_goals(tournament_id,user_id,seconds_per_km,visibility)
   values(t.id,caller,previous.seconds_per_km,'visible')
   on conflict(tournament_id,user_id) do update set seconds_per_km=excluded.seconds_per_km;
 end if;
end;
$$;
revoke all on function private.respond_competition_pace(uuid,integer,text,double precision) from public,anon,authenticated;
grant execute on function private.respond_competition_pace(uuid,integer,text,double precision) to authenticated;
create function public.respond_competition_pace(p_tournament_id uuid,p_expected_revision integer,p_action text,p_seconds double precision)
returns void language sql security invoker set search_path='' as $$
 select private.respond_competition_pace(p_tournament_id,p_expected_revision,p_action,p_seconds);
$$;
revoke all on function public.respond_competition_pace(uuid,integer,text,double precision) from public,anon,authenticated;
grant execute on function public.respond_competition_pace(uuid,integer,text,double precision) to authenticated;
-- Start must not require a numeric pace or affirmative acceptance: a decline
-- or explicit no-target choice is a valid response. Never alter rule versions.
create function private.guard_competition_pace_start()
returns trigger language plpgsql security definer set search_path='' as $$
declare mode text; revision_no integer;
begin
 if new.status<>'active' or old.status='active' then return new; end if;
 select o.mode into mode from public.athlth_competition_pace_options o where o.tournament_id=new.id;
 if mode='hidden' and exists (
  select 1 from public.athlth_tournament_entries e
  where e.tournament_id=new.id and e.removed_at is null and e.response='accepted'
  and not exists(select 1 from public.athlth_competition_pace_goals g where g.tournament_id=new.id and g.user_id=e.user_id)
 ) then raise exception 'Alle deltakere må velge måltempo eller uten måltempo før oppstart'; end if;
 if mode='shared' then
  select max(p.revision) into revision_no from public.athlth_competition_pace_proposals p where p.tournament_id=new.id;
  if revision_no is not null and exists(
   select 1 from public.athlth_tournament_entries e
   where e.tournament_id=new.id and e.removed_at is null and e.response='accepted'
   and not exists(select 1 from public.athlth_competition_pace_responses r where r.tournament_id=new.id and r.revision=revision_no and r.user_id=e.user_id)
  ) then raise exception 'Alle deltakere må svare på siste felles tempoforslag før oppstart'; end if;
 end if;
 return new;
end;
$$;
revoke all on function private.guard_competition_pace_start() from public,anon,authenticated;
create trigger guard_competition_pace_start before update of status on public.athlth_tournaments
for each row execute function private.guard_competition_pace_start();
