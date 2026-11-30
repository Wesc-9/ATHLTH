-- Response-only pace gate; never exposes another participant's hidden target.
CREATE OR REPLACE FUNCTION private.social_workout_pace_gate(p_source_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  d public.social_workout_draft_lobbies%rowtype;
  mode text;
  latest_action text;
begin
  select * into d from public.social_workout_draft_lobbies where source_workout_id=p_source_id;
  if not found or auth.uid() is null or auth.uid() not in (d.owner_id,d.partner_id)
     or d.cancelled_at is not null then return 'unavailable'; end if;
  select o.mode into mode from public.social_workout_lobby_pace_options o where o.source_workout_id=p_source_id;
  if mode='hidden' then
    if not exists(select 1 from public.social_workout_lobby_pace_goals g where g.source_workout_id=p_source_id and g.user_id=d.owner_id)
       or not exists(select 1 from public.social_workout_lobby_pace_goals g where g.source_workout_id=p_source_id and g.user_id=d.partner_id)
    then return 'waiting_personal_response'; end if;
  elsif mode='shared' then
    select p.action into latest_action from public.social_workout_lobby_pace_proposals p
      where p.source_workout_id=p_source_id order by p.revision desc limit 1;
    if latest_action='propose' then return 'waiting_shared_response'; end if;
  end if;
  return 'ready';
end;
$function$;
revoke all on function private.social_workout_pace_gate(uuid) from public, anon, authenticated;
grant execute on function private.social_workout_pace_gate(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.social_workout_pace_gate(p_source_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select private.social_workout_pace_gate(p_source_id);
$function$;
revoke all on function public.social_workout_pace_gate(uuid) from public, anon, authenticated;
grant execute on function public.social_workout_pace_gate(uuid) to authenticated;
CREATE OR REPLACE FUNCTION private.guard_social_workout_pace_start()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  source_id uuid;
begin
  if old.coordinated_start_at is not null or new.coordinated_start_at is null then return new; end if;
  if new.invite_payload #>> '{workout,id}' is null then return new; end if;
  source_id := (new.invite_payload #>> '{workout,id}')::uuid;
  if not exists(select 1 from public.social_workout_lobby_pace_options o
                where o.source_workout_id=source_id and o.mode in ('shared','hidden')) then return new; end if;
  if auth.uid() is null or auth.uid() <> new.creator_id then
    raise exception 'Only the organizer may schedule this start' using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(source_id::text,48219));
  if private.social_workout_pace_gate(source_id) <> 'ready' then
    raise exception 'Resolve the pace invitation before coordinated start' using errcode='23514';
  end if;
  return new;
end;
$function$;
revoke all on function private.guard_social_workout_pace_start() from public, anon, authenticated;
CREATE TRIGGER guard_social_workout_pace_start BEFORE UPDATE OF coordinated_start_at ON public.social_workout_sessions FOR EACH ROW EXECUTE FUNCTION private.guard_social_workout_pace_start();
