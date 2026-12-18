-- New negotiated fixtures only. Existing accepted agreements retain their rules.
create function private.club_fair_time() returns trigger language plpgsql set search_path='' as $$
begin
 if new.metric='time' and new.aggregation='total' and new.short_team_policy='normal'
    and new.status='pending' then new.short_team_policy:='handicap'; end if;
 return new;
end $$;
revoke all on function private.club_fair_time() from public,anon,authenticated;
create trigger club_fair_time before insert or update of short_team_policy,metric,aggregation
 on public.arena_club_match_proposals for each row execute function private.club_fair_time();

-- All clubs use the same civil year, including when a member is travelling.
create function private.club_year_start(y integer) returns timestamptz
 language sql stable strict set search_path='' as $$ select make_timestamptz(y,1,1,0,0,0,'Europe/Oslo') $$;
revoke all on function private.club_year_start(integer) from public,anon,authenticated;
create or replace function public.arena_club_season_history(p_club uuid,p_year integer)
returns table(id uuid,title text,opponent text,starts_at timestamptz,outcome text,own_score numeric,opponent_score numeric,metric text,aggregation text)
language plpgsql stable security definer set search_path='' as $$
declare item record; result jsonb; home boolean; season_start timestamptz; season_end timestamptz;
begin
 if auth.uid() is null or p_club is null or p_year is null or p_year not between 2026 and 2100
 or not (coalesce(private.can_manage_community_group(p_club),false) or exists(
  select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=auth.uid()))
 then raise exception 'Club membership required'; end if;
 season_start:=private.club_year_start(p_year);
 season_end:=private.club_year_start(p_year+1);
 for item in select p.* from public.arena_club_match_proposals p
  join public.arena_club_event_links l on l.match_id=p.id and l.approved_at is not null
  join public.athlth_tournaments t on t.id=l.tournament_id and t.status='completed'
  where p.status='accepted' and p_club in(p.challenger_club_id,p.opponent_club_id)
    and p.starts_at>=season_start and p.starts_at<season_end
  order by p.starts_at desc limit 100
 loop
  result:=public.arena_club_match_result(item.id);
  if result->>'state'='completed' then
   home:=item.challenger_club_id=p_club;
   id:=item.id;title:=item.title;opponent:=case when home then item.opponent_name else item.challenger_name end;
   starts_at:=item.starts_at;metric:=item.metric;aggregation:=item.aggregation;
   outcome:=case when result->>'winner'='draw' then 'draw'
      when (home and result->>'winner'='home') or (not home and result->>'winner'='away') then 'win' else 'loss' end;
   own_score:=(result->>case when home then 'home_score' else 'away_score' end)::numeric;
   opponent_score:=(result->>case when home then 'away_score' else 'home_score' end)::numeric;
   return next;
  end if;
 end loop;
end $$;

create or replace function public.arena_club_player_statistics_v2(p_club uuid,p_year integer)
returns table(user_id uuid,name text,rounds bigint,approved bigint,missed bigint,captain_rounds bigint,yellow_cards bigint,mvp_bonus numeric,total_points numeric)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or p_club is null or p_year is null or p_year not between 2026 and 2100
 or not (coalesce(private.can_manage_community_group(p_club),false) or exists(select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=auth.uid()))
 then raise exception 'Club membership required'; end if;
 return query with fixtures as materialized (
  select p.*,l.tournament_id,l.candidate_id,public.arena_club_match_result(p.id) result
  from public.arena_club_match_proposals p join public.arena_club_event_links l on l.match_id=p.id and l.approved_at is not null
  join public.athlth_tournaments t on t.id=l.tournament_id and t.status='completed'
  where p.status='accepted' and p_club in(p.challenger_club_id,p.opponent_club_id)
  and p.starts_at>=private.club_year_start(p_year) and p.starts_at<private.club_year_start(p_year+1)
 ), measured as (
  select f.id match_id,r.user_id,r.club_id,r.slot,f.metric,f.aggregation,f.short_team_policy,f.team_size,f.captain_double,
   s.state,coalesce(pr.username,'Utøver')::text player_name,
   case when s.state='approved' and s.submitted_at between f.starts_at and f.ends_at and s.score>=0 and s.score<=100000000
    and (f.metric<>'time' or s.score>0) then s.score end score,
   exists(select 1 from private.arena_club_started_captains cap where cap.match_id=f.id and cap.club_id=r.club_id and cap.user_id=r.user_id) captain,
   f.yellow_cards and s.state='missed' and s.submitted_at is null yellow,
   coalesce((select sum((award->>'bonus')::numeric) from jsonb_array_elements(coalesce(f.result->'own_mvp','[]'::jsonb)) award
    where (award->>'user_id')::uuid=r.user_id),0) bonus,
   count(*) over(partition by f.id,r.club_id) actual_size
  from fixtures f join public.arena_club_match_roster r on r.match_id=f.id and r.response='accepted'
  join private.athlth_shared_event_scores s on s.tournament_id=f.tournament_id and s.candidate_id=f.candidate_id and s.user_id=r.user_id
  left join public.profiles pr on pr.id=r.user_id
  where f.result->>'state'='completed'
 ), individual as (
  select a.*,case when a.aggregation='points' then
    private.arena_club_duel_points(a.score,b.score,a.metric='time',a.captain,a.captain_double)*
    case when a.short_team_policy='handicap' then a.team_size::numeric/a.actual_size else 1 end
    -case when a.yellow then case when a.captain then 2 else 1 end else 0 end+a.bonus
    else 0 end net
  from measured a left join measured b on b.match_id=a.match_id and b.slot=a.slot and b.club_id<>a.club_id
  where a.club_id=p_club
 )
 select a.user_id,a.player_name,count(*),count(*) filter(where a.state='approved'),count(*) filter(where a.state='missed'),
 count(*) filter(where a.captain),count(*) filter(where a.yellow),sum(a.bonus),sum(a.net)
 from individual a group by a.user_id,a.player_name order by sum(a.net) desc,count(*) desc,a.player_name;
end $$;

-- Keep the original swap checks. Rebuilding a previously linked fixture
-- is atomic with the swap. Never carry over the opposing side's approval.
create function public.arena_club_swap_and_prepare(p_match uuid,p_club uuid,p_outgoing uuid,p_incoming uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare had_link boolean;
begin
 if auth.uid() is null or not coalesce(private.can_manage_community_group(p_club),false)
 then raise exception 'Club administrator required'; end if;
 perform 1 from public.arena_club_match_proposals where id=p_match for update;
 had_link:=exists(select 1 from public.arena_club_event_links where match_id=p_match);
 perform public.arena_substitute_club_reserve(p_match,p_club,p_outgoing,p_incoming);
 if had_link then
  perform public.arena_prepare_club_event(p_match,p_club);
  if clock_timestamp()>=(select starts_at from public.arena_club_match_proposals where id=p_match)
  then raise exception 'Start deadline passed'; end if;
 end if;
 return had_link;
end $$;
revoke all on function public.arena_club_swap_and_prepare(uuid,uuid,uuid,uuid) from public,anon;
grant execute on function public.arena_club_swap_and_prepare(uuid,uuid,uuid,uuid) to authenticated;

create table private.club_round_changes (
 id uuid primary key default gen_random_uuid(),
 match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 side uuid not null references public.community_groups(id) on delete cascade,
 author uuid not null, action text not null check(action in ('omit','postpone','replace')),
 starts timestamptz, registration timestamptz, lineup timestamptz, ends timestamptz,
 target uuid, label text, target_value numeric, state text not null default 'pending',
 decided_by uuid, replacement uuid, created_at timestamptz not null default now()
);
alter table private.club_round_changes enable row level security;
revoke all on private.club_round_changes from public,anon,authenticated;
create unique index club_one_round_change on private.club_round_changes(match_id) where state in ('pending','approved');

create function public.arena_club_round_change(p_match uuid,p_club uuid,p_action text,p_details jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare v public.arena_club_match_proposals%rowtype; c private.club_round_changes%rowtype;
 sid uuid; other_side uuid; who uuid:=auth.uid(); next_id uuid; is_cardio boolean; label_now text; value_now numeric;
begin
 if who is null or p_club is null or not coalesce(private.can_manage_community_group(p_club),false)
 then raise exception 'Club administrator required'; end if;
 select series_id into sid from public.arena_club_match_proposals where id=p_match;
 if sid is null then raise exception 'Series required'; end if;
 perform pg_advisory_xact_lock(hashtextextended('club-response:'||sid::text,0));
 select * into v from public.arena_club_match_proposals where id=p_match for update;
 if not found or v.series_id is distinct from sid or v.status<>'accepted'
 or p_club not in (v.challenger_club_id,v.opponent_club_id)
 or (public.arena_club_match_result(v.id)->>'state') is distinct from 'cancelled'
 then raise exception 'Only cancelled series rounds can change'; end if;
 other_side:=case when p_club=v.challenger_club_id then v.opponent_club_id else v.challenger_club_id end;
 is_cardio:=v.arena_template_id is not null;
 if p_action in ('approve','reject','withdraw') then
  select * into c from private.club_round_changes where match_id=p_match and state='pending'
   and id=(p_details->>'request')::uuid for update;
  if not found or (p_action='withdraw' and c.side<>p_club)
   or (p_action<>'withdraw' and (c.side<>other_side or c.author=who))
  then raise exception 'Invalid or stale decision'; end if;
  if p_action<>'approve' then
   update private.club_round_changes set state=p_action,decided_by=who where id=c.id;
   return;
  end if;
  if not exists(select 1 from public.community_groups g where g.id=c.side and g.creator_id=c.author)
     and not exists(select 1 from public.community_group_members m where m.group_id=c.side and m.user_id=c.author and m.role in ('owner','admin'))
  then raise exception 'Proposing administrator no longer authorised'; end if;
 else
  if p_action is null or p_action not in ('postpone','replace','omit') then raise exception 'Invalid action'; end if;
  c.action:=p_action;
  if p_action<>'omit' then
   c.starts:=(p_details->>'start')::timestamptz;
   c.registration:=(p_details->>'registration')::timestamptz;
   c.lineup:=(p_details->>'lineup')::timestamptz;
   c.ends:=c.starts+(v.ends_at-v.starts_at);
   c.target:=case when p_action='replace' then (p_details->>'target')::uuid else coalesce(v.arena_template_id,v.exercise_id) end;
   if p_action='replace' and c.target=coalesce(v.arena_template_id,v.exercise_id) then raise exception 'Choose a different exercise'; end if;
  end if;
 end if;
 if c.action<>'omit' then
  if c.starts is null or c.registration is null or c.lineup is null or not isfinite(c.starts)
   or not (clock_timestamp()<c.registration and c.registration<c.lineup and c.lineup<c.starts)
   or c.starts>now()+interval '180 days' or exists(
    select 1 from public.arena_club_match_proposals p where p.series_id=sid and p.id<>v.id
    and p.schedule_state<>'cancelled' and p.starts_at<c.ends and p.ends_at>c.starts)
  then raise exception 'Invalid or overlapping dates'; end if;
  if is_cardio then
   select a.title,a.target_value into label_now,value_now from public.athlth_tournament_activity_templates a where a.id=c.target and a.is_active
    and private.arena_club_metric_matches(v.metric,a.metric) and a.target_value>0
    and (c.action='replace' or a.target_value=v.arena_template_target);
  else
   select e.name into label_now from public.exercise_catalog e where e.id=c.target and e.is_published
    and not e.competition_hold_only and e.category in ('strength','core','strength-endurance','carry','conditioning');
  end if;
  if label_now is null or (p_action='approve' and (label_now is distinct from c.label or value_now is distinct from c.target_value)) then raise exception 'Invalid exercise'; end if;
 end if;
 if p_action<>'approve' then
  insert into private.club_round_changes(match_id,side,author,action,starts,registration,lineup,ends,target,label,target_value)
   values(v.id,p_club,who,c.action,c.starts,c.registration,c.lineup,c.ends,c.target,label_now,value_now);
  return;
 end if;
 if c.action<>'omit' then
  -- Use the authorised caller's side as initiator, then restore the original
  -- home/away ordering before the new fixture becomes visible.
  next_id:=public.arena_propose_club_match_v6(p_club,other_side,
    case when c.action='replace' then left(label_now,80) else v.title end,'team',c.starts,c.ends,
    v.aggregation,v.metric,v.team_size,case when not is_cardio then c.target end,c.registration,c.lineup,
    v.selection_mode,v.short_team_policy,v.minimum_team_size,
    v.aggregation='points' and v.yellow_cards,v.captain_double,v.absence_percent,v.mvp_points,
    case when is_cardio then c.target end,coalesce(v.weight_reps,1),coalesce(v.weight_basis,'totalKilograms'));
  update public.arena_club_match_proposals set status='cancelled',series_id=null,series_title=null,
    round_number=null,round_count=null where id=v.id;
  update public.arena_club_match_proposals set challenger_club_id=v.challenger_club_id,opponent_club_id=v.opponent_club_id,
   challenger_name=v.challenger_name,opponent_name=v.opponent_name,series_id=sid,series_title=v.series_title,
   round_number=v.round_number,round_count=v.round_count,status='accepted',responded_by=who,responded_at=now(),created_by=c.author
   where id=next_id;
 end if;
 update private.club_round_changes set state='approved',decided_by=who,replacement=next_id where id=c.id;
end $$;
revoke all on function public.arena_club_round_change(uuid,uuid,text,jsonb) from public,anon;
grant execute on function public.arena_club_round_change(uuid,uuid,text,jsonb) to authenticated;
create function private.club_series_final(total integer, present integer, finished integer, omitted integer)
returns boolean language sql immutable strict set search_path='' as $$
 select finished>0 and finished+omitted=total and present=total
$$;
revoke all on function private.club_series_final(integer,integer,integer,integer) from public,anon,authenticated;
create or replace function public.arena_club_series_summary(p_series uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare first_round public.arena_club_match_proposals%rowtype; fixture public.arena_club_match_proposals%rowtype;
 result jsonb; items jsonb:='[]'::jsonb; home numeric:=0; away numeric:=0; completed integer:=0; n integer:=0; cancelled integer:=0; omitted integer:=0; change jsonb;
begin
 select * into first_round from public.arena_club_match_proposals p where p.series_id=p_series order by p.round_number limit 1;
 if not found or auth.uid() is null or first_round.status<>'accepted' or not (
 coalesce(private.can_manage_community_group(first_round.challenger_club_id),false) or coalesce(private.can_manage_community_group(first_round.opponent_club_id),false)
 or exists(select 1 from public.community_group_members m where m.user_id=auth.uid() and m.group_id in(first_round.challenger_club_id,first_round.opponent_club_id)))
 then raise exception 'Club membership required'; end if;
 for fixture in select * from public.arena_club_match_proposals p where p.series_id=p_series order by p.round_number loop
  n:=n+1;
  result:=public.arena_club_match_result(fixture.id);
  change:=null;
  if result->>'state'='cancelled' then
   if exists(select 1 from private.club_round_changes c where c.match_id=fixture.id and c.state='approved' and c.action='omit') then
    omitted:=omitted+1;
    result:=jsonb_build_object('state','omitted');
   else
    select jsonb_build_object('id',c.id,'action',c.action,'side',c.side,'label',c.label,
      'registration',extract(epoch from c.registration),'lineup',extract(epoch from c.lineup),
      'starts',extract(epoch from c.starts),'ends',extract(epoch from c.ends),'mine',c.author=auth.uid())
    into change from private.club_round_changes c where c.match_id=fixture.id and c.state='pending';
   end if;
  end if;
  if result->>'state'='completed' then
   completed:=completed+1;
   home:=home+case result->>'winner' when 'home' then 1 when 'draw' then 0.5 else 0 end;
   away:=away+case result->>'winner' when 'away' then 1 when 'draw' then 0.5 else 0 end;
  elsif result->>'state'='cancelled' then cancelled:=cancelled+1; end if;
  items:=items||jsonb_build_array(jsonb_build_object('id',fixture.id,'change',change,'state',result->>'state','winner',case when result->>'state'='completed' then result->>'winner' end,
   'home_score',case when result->>'state'='completed' then result->'home_score' end,
   'away_score',case when result->>'state'='completed' then result->'away_score' end));
 end loop;
 return jsonb_build_object('home',home,'away',away,'completed',completed,'total',first_round.round_count-omitted,
  'cancelled',cancelled,'final',private.club_series_final(first_round.round_count,n,completed,omitted),'rounds',items);
end $$;

-- Notify only. The authenticated snapshots remain the sole source of scores.
create table public.arena_club_signals(
 scope_id uuid not null, audience uuid not null, match_id uuid not null references public.arena_club_match_proposals(id) on delete cascade,
 revision uuid not null default gen_random_uuid(),primary key(scope_id,audience));
alter table public.arena_club_signals enable row level security;
revoke all on public.arena_club_signals from public,anon,authenticated;
grant select on public.arena_club_signals to authenticated;

create function private.club_signal_allowed(fixture uuid, audience_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
 select 1 from public.arena_club_match_proposals p where p.id=fixture and p.status='accepted'
 and (case when audience_id=fixture then
  coalesce(private.can_manage_community_group(p.challenger_club_id),false) or
  coalesce(private.can_manage_community_group(p.opponent_club_id),false) or
  exists(select 1 from public.community_group_members m where m.group_id in(p.challenger_club_id,p.opponent_club_id) and m.user_id=auth.uid())
 else private.arena_club_viewer_side(p.id)=audience_id end))
$$;
revoke all on function private.club_signal_allowed(uuid,uuid) from public,anon;
grant execute on function private.club_signal_allowed(uuid,uuid) to authenticated;
create policy club_signal_read on public.arena_club_signals for select to authenticated
 using (private.club_signal_allowed(match_id,audience));

create function private.club_signal_emit() returns trigger language plpgsql security definer set search_path='' as $$
declare fixture uuid; audience_id uuid; series uuid;
begin
 if tg_table_name='athlth_shared_event_scores' then
  select l.match_id,r.club_id into fixture,audience_id from public.arena_club_event_links l
   join public.arena_club_match_roster r on r.match_id=l.match_id and r.user_id=new.user_id
   where l.tournament_id=new.tournament_id and l.candidate_id=new.candidate_id and l.approved_at is not null;
  if fixture is null then return new; end if;
 elsif tg_table_name='arena_club_match_proposals' then
  if new.status<>'accepted' then return new; end if;
  fixture:=new.id;
 else fixture:=new.match_id;
 end if;
 insert into public.arena_club_signals(scope_id,audience,match_id)
 values(fixture,coalesce(audience_id,fixture),fixture)
 on conflict(scope_id,audience) do update set revision=excluded.revision;
 if audience_id is null then
  select series_id into series from public.arena_club_match_proposals where id=fixture;
  if series is not null then
   insert into public.arena_club_signals(scope_id,audience,match_id) values(series,fixture,fixture)
   on conflict(scope_id,audience) do update set revision=excluded.revision;
  end if;
 end if;
 return new;
end $$;
revoke all on function private.club_signal_emit() from public,anon,authenticated;
create trigger club_signal_score after insert or update of state,score on private.athlth_shared_event_scores
 for each row execute function private.club_signal_emit();
create trigger club_signal_match after update of schedule_state,status on public.arena_club_match_proposals
 for each row execute function private.club_signal_emit();
create trigger club_signal_link after insert or update of approved_at on public.arena_club_event_links
 for each row execute function private.club_signal_emit();
create trigger club_signal_change after insert or update on private.club_round_changes
 for each row execute function private.club_signal_emit();
do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime' and not puballtables)
 and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='arena_club_signals')
 then alter publication supabase_realtime add table public.arena_club_signals; end if;
end $$;
