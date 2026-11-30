-- Return response status only. Never expose hidden goals or choice values.
create function private.competition_pace_gate(p_tournament uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare mode_name text; rev integer; remaining integer; my_pending boolean;
begin
 if auth.uid() is null or not exists (
   select 1 from public.athlth_tournament_entries e
   where e.tournament_id=p_tournament and e.user_id=auth.uid()
     and e.removed_at is null and e.response in ('accepted','invited')
 ) then return jsonb_build_object('available',false,'remaining',0,'my_pending',false); end if;
 select o.mode into mode_name from public.athlth_competition_pace_options o where o.tournament_id=p_tournament;
 select max(p.revision) into rev from public.athlth_competition_pace_proposals p where p.tournament_id=p_tournament;
 select count(*)::integer, coalesce(bool_or(e.user_id=auth.uid()),false)
 into remaining,my_pending from public.athlth_tournament_entries e
 where e.tournament_id=p_tournament and e.removed_at is null and e.response='accepted'
 and ((mode_name='hidden' and not exists (
   select 1 from public.athlth_competition_pace_goals g where g.tournament_id=p_tournament and g.user_id=e.user_id
 )) or (mode_name='shared' and rev is not null and not exists (
   select 1 from public.athlth_competition_pace_responses r
   where r.tournament_id=p_tournament and r.revision=rev and r.user_id=e.user_id
 )));
 return jsonb_build_object('available',true,'remaining',remaining,'my_pending',my_pending);
end;
$$;
revoke all on function private.competition_pace_gate(uuid) from public,anon,authenticated;
grant execute on function private.competition_pace_gate(uuid) to authenticated;
create function public.competition_pace_gate(p_tournament uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select private.competition_pace_gate(p_tournament);
$$;
revoke all on function public.competition_pace_gate(uuid) from public,anon,authenticated;
grant execute on function public.competition_pace_gate(uuid) to authenticated;
