-- Planned group rooms reuse existing participant RLS, invitations and ready gates.
-- The source workout UUID is the room UUID: retries cannot create another lobby.
create function public.create_planned_group_workout_lobby(
 p_source uuid, p_payload jsonb, p_creator_name text, p_creator_username text, p_friends jsonb
) returns uuid language plpgsql security invoker set search_path='' as $$
declare
 actor uuid := auth.uid();
 guests uuid[];
 existing_guests uuid[];
 existing_room public.social_workout_sessions%rowtype;
 snapshot jsonb;
 payload jsonb;
begin
 if actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
 if p_source is null or jsonb_typeof(p_friends) is distinct from 'array'
    or jsonb_array_length(p_friends) not between 2 and 5
    or jsonb_typeof(p_payload->'workout') is distinct from 'object'
 then raise exception 'Invalid planned group invitation' using errcode='22023'; end if;
 select array_agg(distinct (v->>'id')::uuid order by (v->>'id')::uuid) into guests
 from jsonb_array_elements(p_friends) v;
 if cardinality(guests) <> jsonb_array_length(p_friends) or actor=any(guests)
    or array_position(guests,null) is not null
 then raise exception 'Invalid group membership' using errcode='22023'; end if;
 if exists(select 1 from unnest(guests) g(id)
           where not private.are_friends(g.id) or private.is_blocked(g.id))
 then raise exception 'All invitees must be mutual unblocked friends' using errcode='42501'; end if;
 snapshot := (p_payload->'workout') - array['gearIDs','spotifyPlaylist','spotifyAutoplayOnStart',
    'spotifyIntervalTrack','targetPaceSecondsPerKilometer','ghostTargetDurationSeconds','ghostUpdates',
    'lobbyRouteFreeGhostEnabled','sharedSourceOwnerID','sharedSourceSessionID','invitedPartnerID'];
 if (snapshot->>'id')::uuid is distinct from p_source
    or (snapshot->>'plannedGroupLobbyID')::uuid is distinct from p_source
    or snapshot->>'scheduledStart' is null
    or nullif(btrim(snapshot->>'title'),'') is null or snapshot->>'kind' is null
    or p_payload->>'participationMode' not in ('physical','remote')
    or p_payload->>'participationMode' is null
 then raise exception 'Invalid group workout snapshot' using errcode='22023'; end if;
 snapshot := snapshot || jsonb_build_object('allowInviteeExercises',false);
 payload := p_payload || jsonb_build_object('workout',snapshot,
   'maxParticipants',cardinality(guests)+1,'startIndependently',false);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_source::text,73951));
 select * into existing_room from public.social_workout_sessions where id=p_source;
 if found then
   select array_agg(user_id order by user_id) into existing_guests
   from public.social_workout_participants where session_id=p_source and user_id<>actor;
   if existing_room.creator_id is distinct from actor or existing_room.status<>'active'
      or existing_room.coordinated_start_at is not null
      or (existing_room.invite_payload #>> '{workout,plannedGroupLobbyID}')::uuid is distinct from p_source
      or existing_guests is distinct from guests
      or (existing_room.invite_payload-'createdAt') is distinct from (payload-'createdAt')
   then raise exception 'Group lobby already exists with another recipe or membership' using errcode='23505'; end if;
   return p_source;
 end if;
 if exists(select 1 from public.social_workout_draft_lobbies d where d.source_workout_id=p_source)
 then raise exception 'A two-person draft already exists' using errcode='23505'; end if;
 insert into public.social_workout_sessions(id,creator_id,title,workout_kind,status,started_at,invite_payload,workout_phase)
 values(p_source,actor,snapshot->>'title',snapshot->>'kind','active',now(),payload,'planned');
 insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot,username_snapshot,responded_at)
 values(p_source,actor,actor,'creator',left(coalesce(nullif(p_creator_name,''),'Athlete'),100),left(p_creator_username,100),now());
 insert into public.social_workout_participants(session_id,user_id,invited_by,state,display_name_snapshot,username_snapshot)
 select p_source,(v->>'id')::uuid,actor,'invited',left(coalesce(nullif(v->>'name',''),'Athlete'),100),left(v->>'username',100)
 from jsonb_array_elements(p_friends) v;
 return p_source;
end;
$$;
revoke all on function public.create_planned_group_workout_lobby(uuid,jsonb,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.create_planned_group_workout_lobby(uuid,jsonb,text,text,jsonb) to authenticated;
