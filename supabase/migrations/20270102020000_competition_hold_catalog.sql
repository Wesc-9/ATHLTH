-- Timed holds the competition picker offers from the exercise library.
-- The id is the first 16 bytes of SHA-256('athlth-native:' || slug),
-- the same identity ExerciseLibraryStore and register-competition-exercise use.
-- Plank, side plank, weighted plank and wall sit are holds. Club lift
-- pickers keep excluding competition_hold_only, so they are not scored as reps.
insert into public.exercise_catalog
 (id, slug, name, summary, instructions, primary_muscles, secondary_muscles, equipment,
  category, source_label, is_published, competition_hold_only)
select substring(encode(sha256(convert_to('athlth-native:' || seed.slug, 'UTF8')), 'hex'), 1, 32)::uuid,
       'athlth-native-' || seed.slug,
       seed.name,
       seed.summary,
       seed.instructions,
       seed.primary_muscles,
       seed.secondary_muscles,
       seed.equipment,
       'strength',
       'ATHLTH Native · Competition',
       true,
       true
from (values
  ('plank', 'Plank',
   'Brace the abdomen and hold a straight line from head to heel.',
   array['Brace the abdomen and hold a straight line from head to heel.']::text[],
   array['Core']::text[], array['Shoulders']::text[], array['Bodyweight']::text[]),
  ('side-plank', 'Side Plank',
   'Support yourself on one forearm and keep the hips lifted in a straight line.',
   array['Support yourself on one forearm and keep the hips lifted in a straight line.']::text[],
   array['Core']::text[], array['Shoulders']::text[], array['Bodyweight']::text[]),
  ('weighted-plank', 'Weighted Plank',
   'A forearm plank with a weight plate. The result is how long the hold lasts.',
   array['A forearm plank with a weight plate. The result is how long the hold lasts.']::text[],
   array['Core']::text[], array['Shoulders', 'Glutes']::text[], array['Weight Plate']::text[]),
  ('wall-sit', 'Wall Sit',
   'Back against the wall, hips and knees at 90 degrees, feet flat on the floor. The result is how long the hold lasts.',
   array['Stand with the back against a wall and the feet flat, about a step forward.',
         'Slide down until the hips and knees are at 90 degrees.',
         'Hold. The result is how long the position lasts.']::text[],
   array['Quads']::text[], array['Glutes', 'Core']::text[], array['Bodyweight']::text[])
) as seed(slug, name, summary, instructions, primary_muscles, secondary_muscles, equipment)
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
