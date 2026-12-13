create function public.enable_planned_group_independent_start(p_session uuid,p_revision integer)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 update public.social_workout_sessions
 set invite_payload=jsonb_set(invite_payload,'{startIndependently}','true'::jsonb,true),updated_at=now()
 where id=p_session and creator_id=auth.uid() and status='active' and workout_phase='planned'
 and coordinated_start_at is null and invite_payload#>>'{workout,plannedGroupLobbyID}' is not null
 and coalesce((invite_payload->>'groupRecipeRevision')::integer,0)=p_revision;
 return found;
end $$;
revoke all on function public.enable_planned_group_independent_start(uuid,integer) from public,anon,authenticated;
grant execute on function public.enable_planned_group_independent_start(uuid,integer) to authenticated;

