-- Isolated fixture. Never use real club data.
begin;
do $test$
declare
 home uuid:=gen_random_uuid(); away uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid();
 sid uuid:=gen_random_uuid(); fixture uuid:=gen_random_uuid(); second_id uuid:=gen_random_uuid(); exercise uuid;
 req uuid; res jsonb; replacement uuid; details jsonb;
begin
 if private.club_year_start(2027) is distinct from '2026-12-31 23:00:00+00'::timestamptz
 or private.club_series_final(3,3,1,1) or private.club_series_final(3,3,0,3)
 or not private.club_series_final(3,3,2,1) then raise exception 'Season or finality mismatch'; end if;
 if has_function_privilege('anon','public.arena_club_round_change(uuid,uuid,text,jsonb)','execute')
 or has_table_privilege('authenticated','public.arena_club_signals','insert') then raise exception 'Permission mismatch'; end if;
 insert into auth.users(id) values(a),(b);
 insert into public.profiles(id) values(a),(b) on conflict(id) do nothing;
 insert into public.community_groups(id,creator_id,name,summary,location_name,visibility,join_mode,members_can_create_content)
 values(home,a,'Test Home','Test fixture','Oslo','public','open',false),
       (away,b,'Test Away','Test fixture','Oslo','public','open',false);
 insert into public.community_group_members(group_id,user_id,role) values(home,a,'owner'),(away,b,'owner') on conflict do nothing;
 perform set_config('request.jwt.claim.sub',a::text,true);
 select e.id into strict exercise from public.exercise_catalog e where e.is_published and not e.competition_hold_only
  and e.category in ('strength','core','strength-endurance','carry','conditioning') order by e.id limit 1;
 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
 format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric)
 values(gen_random_uuid(),home,away,'Test Home','Test Away','Timing','team',now()+interval '1 day',now()+interval '2 days',
 'pending',a,5,'normal',2,'total','time');
 if not exists(select 1 from public.arena_club_match_proposals where challenger_club_id=home and short_team_policy='handicap')
 then raise exception 'Unequal times must be scaled'; end if;
 update public.arena_club_match_proposals set status='cancelled' where challenger_club_id=home and status='pending';
 insert into public.arena_club_match_proposals(id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,
  format,starts_at,ends_at,status,created_by,team_size,short_team_policy,minimum_team_size,aggregation,metric,exercise_id,
  series_id,series_title,round_number,round_count,schedule_state)
 select case when i=1 then fixture else second_id end,home,away,'Test Home','Test Away','Fixture','team',
 now()-i*interval '1 day',now()-i*interval '1 day'+interval '1 hour','accepted',a,5,'normal',2,'total','repetitions',exercise,
 sid,'Test series',i,2,'cancelled' from generate_series(1,2) i;
 perform public.arena_club_round_change(fixture,home,'omit','{}');
 select id into strict req from private.club_round_changes where match_id=fixture;
 begin
  perform public.arena_club_round_change(fixture,home,'approve',jsonb_build_object('request',req));
  raise exception 'Self approval allowed';
 exception when raise_exception then
  if sqlerrm <> 'Invalid or stale decision' then raise; end if;
 end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.arena_club_round_change(fixture,away,'approve',jsonb_build_object('request',req));
 res:=public.arena_club_series_summary(sid);
 if res->>'total' is distinct from '1' or res->'rounds'->0->>'state' is distinct from 'omitted'
 then raise exception 'Agreed omission missing'; end if;
 details:=jsonb_build_object('registration',now()+interval '1 day','lineup',now()+interval '2 days','start',now()+interval '3 days');
 perform public.arena_club_round_change(second_id,away,'postpone',details);
 select id into strict req from private.club_round_changes where match_id=second_id;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.arena_club_round_change(second_id,home,'approve',jsonb_build_object('request',req));
 select id into strict replacement from public.arena_club_match_proposals where series_id=sid and round_number=2
  and status='accepted' and schedule_state='registration' and challenger_club_id=home and exercise_id=exercise;
 if replacement=second_id or not exists(select 1 from public.arena_club_signals where scope_id=sid)
 then raise exception 'New fixture missing'; end if;
end $test$;
rollback;
