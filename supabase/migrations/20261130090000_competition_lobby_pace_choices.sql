-- Optional competition pace choices. Separate from race_rules scoring JSON.
create table public.athlth_competition_pace_options (
 tournament_id uuid primary key references public.athlth_tournaments(id) on delete cascade,
 mode text not null check(mode in ('shared','hidden','open')),
 suggested_seconds double precision check(suggested_seconds between 60 and 3600),
 check(mode='shared' or suggested_seconds is null)
);
create table public.athlth_competition_pace_goals (
 tournament_id uuid not null references public.athlth_tournaments(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 seconds_per_km double precision check(seconds_per_km between 60 and 3600),
 visibility text not null check(visibility in ('visible','after_finish','private')),
 primary key(tournament_id,user_id)
);
alter table public.athlth_competition_pace_options enable row level security;
alter table public.athlth_competition_pace_goals enable row level security;
revoke all on public.athlth_competition_pace_options,public.athlth_competition_pace_goals from public,anon,authenticated;
grant select on public.athlth_competition_pace_options to authenticated;
grant select,insert,update on public.athlth_competition_pace_goals to authenticated;
create policy competition_pace_options_members on public.athlth_competition_pace_options for select to authenticated using (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_pace_options.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited'))
);
create policy competition_pace_goals_read on public.athlth_competition_pace_goals for select to authenticated using (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_pace_goals.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited'))
 and (user_id=(select auth.uid()) or (
 exists(select 1 from public.athlth_tournament_entries e where e.tournament_id=athlth_competition_pace_goals.tournament_id and e.user_id=athlth_competition_pace_goals.user_id and e.removed_at is null and e.response in ('accepted','invited'))
 and ((visibility='visible' and exists(select 1 from public.athlth_competition_pace_options o where o.tournament_id=athlth_competition_pace_goals.tournament_id and o.mode<>'hidden'))
 or (visibility='after_finish' and exists(select 1 from public.athlth_tournaments t where t.id=athlth_competition_pace_goals.tournament_id and t.status='completed')))))
);
create policy competition_pace_goals_insert on public.athlth_competition_pace_goals for insert to authenticated with check (
 user_id=(select auth.uid()) and exists(select 1 from public.athlth_tournament_entries e join public.athlth_tournaments t on t.id=e.tournament_id join public.athlth_competition_pace_options o on o.tournament_id=t.id where e.tournament_id=athlth_competition_pace_goals.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited') and t.status='inviting' and (o.mode<>'hidden' or visibility<>'visible'))
);
create policy competition_pace_goals_update on public.athlth_competition_pace_goals for update to authenticated using (
 user_id=(select auth.uid()) and exists(select 1 from public.athlth_tournament_entries e join public.athlth_tournaments t on t.id=e.tournament_id where e.tournament_id=athlth_competition_pace_goals.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited') and t.status='inviting')
) with check (
 user_id=(select auth.uid()) and exists(select 1 from public.athlth_tournament_entries e join public.athlth_tournaments t on t.id=e.tournament_id join public.athlth_competition_pace_options o on o.tournament_id=t.id where e.tournament_id=athlth_competition_pace_goals.tournament_id and e.user_id=(select auth.uid()) and e.removed_at is null and e.response in ('accepted','invited') and t.status='inviting' and (o.mode<>'hidden' or visibility<>'visible'))
);
-- The existing creation RPC updates the newly inserted tournament. Consume
-- transient invitation fields in the same transaction before saving race_rules.
create function private.capture_competition_pace_invitation()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 mode text;
 seconds double precision;
begin
 if not (new.race_rules ? 'lobbyPaceInvitationMode') and not (new.race_rules ? 'lobbyPaceOwnerSeconds') then return new; end if;
 mode := new.race_rules->>'lobbyPaceInvitationMode';
 seconds := (new.race_rules->>'lobbyPaceOwnerSeconds')::double precision;
 new.race_rules := new.race_rules - 'lobbyPaceInvitationMode' - 'lobbyPaceOwnerSeconds';
 if auth.uid() is null or auth.uid()<>new.owner_id or old.status<>'inviting' or new.status<>'inviting' or not ('running'=any(new.allowed_activities)) then
   raise exception 'Pace invitation not authorized';
 end if;
 if mode not in ('shared','hidden','open') or mode is null or (seconds is not null and not (seconds between 60 and 3600)) then raise exception 'Invalid pace invitation'; end if;
 insert into public.athlth_competition_pace_options(tournament_id,mode,suggested_seconds)
 values(new.id,mode,case when mode='shared' then seconds else null end);
 insert into public.athlth_competition_pace_goals(tournament_id,user_id,seconds_per_km,visibility)
 values(new.id,new.owner_id,seconds,case when mode='hidden' then 'after_finish' else 'visible' end);
 return new;
end;
$$;
revoke all on function private.capture_competition_pace_invitation() from public,anon,authenticated;
create trigger capture_competition_pace_invitation before update of race_rules on public.athlth_tournaments for each row execute function private.capture_competition_pace_invitation();
