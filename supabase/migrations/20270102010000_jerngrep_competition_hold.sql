-- Jerngrep is a loaded static hold in the shared exercise catalog.
-- The id is the first 16 bytes of SHA-256("athlth-native:iron-grip"),
-- the same identity ExerciseLibraryStore and register-competition-exercise use.
-- Competitions measure it as time. Club lift pickers keep excluding
-- competition_hold_only, so it is not offered as a repetition exercise.
insert into public.exercise_catalog
 (id, slug, name, summary, instructions, primary_muscles, secondary_muscles, equipment,
  category, source_label, is_published, competition_hold_only)
select substring(encode(sha256(convert_to('athlth-native:iron-grip','UTF8')),'hex'),1,32)::uuid,
       'athlth-native-iron-grip',
       'Jerngrep',
       'Hold a heavy dumbbell or a farmer handle in each hand with straight arms. The result is how long the grip holds.',
       array[
         'Hold a heavy dumbbell or a farmer handle in each hand with straight arms.',
         'Keep the shoulders down and the trunk braced.',
         'The result is how long the grip holds.'
       ],
       array['Forearms']::text[],
       array['Core']::text[],
       array['Dumbbells']::text[],
       'strength',
       'ATHLTH Native · Competition',
       true,
       true
on conflict (id) do update set
  slug = excluded.slug,
  name = excluded.name,
  summary = excluded.summary,
  instructions = excluded.instructions,
  primary_muscles = excluded.primary_muscles,
  secondary_muscles = excluded.secondary_muscles,
  equipment = excluded.equipment,
  category = excluded.category,
  source_label = excluded.source_label,
  is_published = true,
  competition_hold_only = true,
  updated_at = now();
