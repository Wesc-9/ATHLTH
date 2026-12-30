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
          ) and (coalesce(settings.allow_challenge_invites,'friends')='nobody'$t$),
    ('public.athlth_tournament_create(text,text,uuid,uuid,integer,integer,uuid[],text[])',
     $f$          )
    ) then
        raise exception 'One or more athletes cannot receive this invitation';$f$,
     $t$          )))
    ) then
        raise exception 'One or more athletes cannot receive this invitation';$t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$ event_id:=public.athlth_tournament_create_competition($f$,
     $t$ perform set_config('athlth.club_match',v.id::text,true);
 event_id:=public.athlth_tournament_create_competition($t$),
    ('public.arena_prepare_club_event(uuid,uuid)',
     $f$ 'raceRules',rules));$f$,
     $t$ 'raceRules',rules));
 perform set_config('athlth.club_match','',true);$t$)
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
