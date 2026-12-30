-- A Club match between one athlete from each Club can be made ready and
-- started. The shared event needed three, and the preparation needed four.
-- The rule «clubDuel» says that two are enough, and is only set when exactly
-- two athletes are picked. Everything else in these functions stays as it is.

create or replace function private.athlth_competition_minimum_athletes(p_format text, p_single boolean, p_race jsonb)
returns integer language sql immutable set search_path to '' as $function$
 select case when p_race->>'duelMode'='true' or p_race->>'clubDuel'='true' then 2
  when p_format='cup' then 4 when p_single then 3 else 2 end
$function$;

do $change$
declare
  change record;
  target regprocedure;
  body text;
begin
  for change in select * from (values
    ('public.athlth_tournament_create_competition(text,text,uuid,uuid,integer,integer,uuid[],text[],text,integer,timestamptz,timestamptz,boolean,text[],text,integer,integer,text,integer[],text,boolean,boolean,integer,integer,jsonb)',
     $f$<(case when p_setup->'raceRules'->>'duelMode'='true' then 1 else 2 end)$f$,
     $t$<(case when p_setup->'raceRules'->>'duelMode'='true' or p_setup->'raceRules'->>'clubDuel'='true' then 1 else 2 end)$t$),
    ('private.athlth_competition_start_internal(uuid)',
     $f$is distinct from 'true' and v_count<3 then$f$,
     $t$is distinct from 'true' and v_t.race_rules->>'clubDuel' is distinct from 'true' and v_count<3 then$t$),
    -- «a» and «e» are also variables here, so preparing any match failed.
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$from private.arena_club_representation a join$f$, $t$from private.arena_club_representation chosen join$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$r.user_id=a.user_id and r.club_id=a.club_id$f$, $t$r.user_id=chosen.user_id and r.club_id=chosen.club_id$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$where a.scope_id=coalesce(v.series_id,v.id) and a.user_id=u$f$,
     $t$where chosen.scope_id=coalesce(v.series_id,v.id) and chosen.user_id=u$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$delete from public.athlth_tournament_entries e where e.tournament_id=event_id and e.user_id=actor;$f$,
     $t$delete from public.athlth_tournament_entries entry where entry.tournament_id=event_id and entry.user_id=actor;$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$if exists(select e.user_id from public.athlth_tournament_entries e where e.tournament_id=event_id$f$,
     $t$if exists(select entry.user_id from public.athlth_tournament_entries entry where entry.tournament_id=event_id$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$except select e.user_id from public.athlth_tournament_entries e where e.tournament_id=event_id)$f$,
     $t$except select entry.user_id from public.athlth_tournament_entries entry where entry.tournament_id=event_id)$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$cardinality(all_players)<4$f$, $t$cardinality(all_players)<2$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$invited:=array(select u from unnest(all_players) u where u<>actor);$f$,
     $t$if cardinality(all_players)=2 then rules:=rules||jsonb_build_object('clubDuel',true); end if;
 invited:=array(select u from unnest(all_players) u where u<>actor);$t$)
  ) as listed(signature, old_text, new_text)
  loop
    target := change.signature::regprocedure;
    body := pg_get_functiondef(target);
    if (length(body) - length(replace(body, change.old_text, ''))) <> length(change.old_text) then
      raise exception 'Unexpected definition of %', change.signature;
    end if;
    execute replace(body, change.old_text, change.new_text);
  end loop;
end $change$;
