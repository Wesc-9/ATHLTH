-- An athlete who has said yes to a Club match can be invited to its event.
-- Only the athlete can say that yes, and a block still stops the invitation.
-- Every other competition follows the athlete's own invitation setting.
-- Everything else in these two functions stays as it is.

do $change$
declare
  change record;
  target regprocedure;
  body text;
begin
  for change in select * from (values
    ('public.athlth_tournament_create(text,text,uuid,uuid,integer,integer,uuid[],text[])',
     $f$or coalesce(settings.allow_challenge_invites,'friends')='nobody'$f$,
     $t$or (not exists (
            select 1 from public.arena_club_match_roster agreed
             where agreed.match_id=nullif(current_setting('athlth.club_match',true),'')::uuid
               and agreed.user_id=target.user_id and agreed.response='accepted'
          ) and (coalesce(settings.allow_challenge_invites,'friends')='nobody'$t$,
     $f$          )
    ) then
        raise exception 'One or more athletes cannot receive this invitation';$f$,
     $t$          )))
    ) then
        raise exception 'One or more athletes cannot receive this invitation';$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$ event_id:=public.athlth_tournament_create_competition($f$,
     $t$ perform set_config('athlth.club_match',v.id::text,true);
 event_id:=public.athlth_tournament_create_competition($t$,
     $f$ 'raceRules',rules));$f$,
     $t$ 'raceRules',rules));
 perform set_config('athlth.club_match','',true);$t$)
  ) as listed(signature, first_old, first_new, second_old, second_new)
  loop
    target := change.signature::regprocedure;
    body := pg_get_functiondef(target);
    if (length(body) - length(replace(body, change.first_old, ''))) <> length(change.first_old)
      or (length(body) - length(replace(body, change.second_old, ''))) <> length(change.second_old) then
      raise exception 'Unexpected definition of %', change.signature;
    end if;
    execute replace(replace(body, change.first_old, change.first_new), change.second_old, change.second_new);
  end loop;
end $change$;
