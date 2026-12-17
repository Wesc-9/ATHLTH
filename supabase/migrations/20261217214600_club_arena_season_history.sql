-- Atomic lineup save and membership-scoped season history.
create function public.arena_save_club_lineup(p_match uuid,p_club uuid,p_users uuid[],p_reserves uuid[])
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or p_reserves is null or exists(select 1 from unnest(p_reserves) u where u=any(p_users))
 then raise exception 'Invalid reserve selection'; end if;
 perform public.arena_set_club_roster(p_match,p_club,p_users);
 perform public.arena_set_club_reserves(p_match,p_club,p_reserves);
end $$;
create function public.arena_club_season_history(p_club uuid,p_year integer)
returns table(id uuid,title text,opponent text,starts_at timestamptz,outcome text,own_score numeric,opponent_score numeric,metric text,aggregation text)
language plpgsql stable security definer set search_path='' as $$
declare item record; result jsonb; home boolean; season_start timestamptz; season_end timestamptz;
begin
 if auth.uid() is null or p_club is null or p_year is null or p_year not between 2026 and 2100
 or not (coalesce(private.can_manage_community_group(p_club),false) or exists(
  select 1 from public.community_group_members m where m.group_id=p_club and m.user_id=auth.uid()))
 then raise exception 'Club membership required'; end if;
 season_start:=make_timestamptz(p_year,1,1,0,0,0,'UTC');
 season_end:=make_timestamptz(p_year+1,1,1,0,0,0,'UTC');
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
revoke all on function public.arena_save_club_lineup(uuid,uuid,uuid[],uuid[]),
 public.arena_club_season_history(uuid,integer) from public,anon,authenticated;
grant execute on function public.arena_save_club_lineup(uuid,uuid,uuid[],uuid[]),
 public.arena_club_season_history(uuid,integer) to authenticated;
