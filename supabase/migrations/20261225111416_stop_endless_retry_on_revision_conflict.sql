-- PostgREST runs a transaction again when it fails with 40001. A save based on
-- an old revision fails the same way every time, so one such save kept a
-- database connection busy without end. PT409 is answered at once as
-- 409 Conflict. The messages are unchanged.
do $migration$
declare
  item record;
  changed integer := 0;
begin
  for item in
    select pg_get_functiondef(p.oid) as definition
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where p.prokind = 'f'
      and p.prosrc ~ 'errcode\s*=\s*''40001'''
      and (n.nspname, p.proname) in (
        ('public', 'save_audio_coach_state'),
        ('public', 'athlth_save_goal_document'),
        ('public', 'change_health_profile_state'),
        ('public', 'set_planned_group_ready'),
        ('public', 'validate_social_workout_pace_proposal'),
        ('private', 'save_planned_group_recipe'),
        ('private', 'guard_group_ready_recipe'),
        ('private', 'respond_competition_pace')
      )
  loop
    execute regexp_replace(
      item.definition, 'errcode\s*=\s*''40001''', 'errcode = ''PT409''', 'g'
    );
    changed := changed + 1;
  end loop;
  if changed <> 8 then
    raise exception 'Expected 8 functions, changed %', changed;
  end if;
end
$migration$;
