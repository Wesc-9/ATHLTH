-- Remove a third-party race brand from everything users see. Slugs, ids and tags
-- stay, because saved plans and workouts point at them.
update public.exercise_catalog
   set source_label = 'ATHLTH · Hybrid', source_url = null, updated_at = now()
 where id::text like 'c2000000-%';

-- Open the eight repetition-based stations for competitions again. SkiErg and
-- Rowing are cardio and stay closed.
update public.exercise_catalog
   set is_published = true, updated_at = now()
 where id::text like 'c2000000-%' and category <> 'cardio';

update public.workout_template_catalog as w
   set title = v.title, summary = v.summary, source_label = 'ATHLTH',
       source_url = null, updated_at = now(),
       blocks = replace(w.blocks::text, 'as specified by the HYROX PFT',
                        'as specified for the hybrid fitness test')::jsonb
  from (values
    ('hyrox-full-race-simulation', 'Hybrid Race Simulation',
     'Full race-order simulation: eight 1 km runs alternating with eight stations.'),
    ('hyrox-half-simulation', 'Hybrid Race Half Simulation',
     'A shorter race-order session using 500 m runs and approximately half station volume.'),
    ('hyrox-pft', 'Hybrid Fitness Test',
     'A timed test of running and functional stations.'),
    ('hyrox-compromised-800s', 'Compromised 800s',
     'Four 800 m runs paired with stations to practise running while carrying fatigue.'),
    ('hyrox-density', 'Station Density',
     '400 m running before every station with reduced station volume for a dense session.'),
    ('hyrox-sled-carry-engine', 'Sled & Carry Engine',
     'Strength-endurance session focused on sleds, carries and controlled running.')
  ) as v(slug, title, summary)
 where w.slug = v.slug;
