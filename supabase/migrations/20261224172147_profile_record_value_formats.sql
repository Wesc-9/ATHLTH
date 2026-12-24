-- Friends could not see records written as "122 kg × 10", "1h 27m" or "22.3k kg".
-- Changes only the allowed value format in the existing function. Audience,
-- section and block checks, owner and grants stay as they are.
DO $migration$
DECLARE
  target regprocedure := 'private.athlth_read_profile_sections(uuid)'::regprocedure;
  definition text := pg_get_functiondef(target);
  old_rule text := $old$value ~ '^[0-9][0-9 .,:+/%×–-]*( ?(km|m|kg|lb|min|t|s|h|reps|steg|steps|økter|sets|sett|kcal|/km|sek|timer))?$'$old$;
  new_rule text := $new$value ~ '^[0-9][0-9\s\u00A0\u202F.,:+/%×–-]*((km|m|hm|kg|k kg|M kg|mill\. kg|tonn|lb|min|t|s|h|reps|steg|steps|økter|sets|sett|kcal|sek|timer)(?![[:alpha:]])[0-9\s\u00A0\u202F.,:+/%×–-]*)*$'$new$;
BEGIN
  IF position(new_rule IN definition) > 0 THEN RETURN; END IF;
  IF position(old_rule IN definition) = 0 THEN
    RAISE EXCEPTION 'athlth_read_profile_sections has an unexpected value rule';
  END IF;
  EXECUTE replace(definition, old_rule, new_rule);
END
$migration$;
