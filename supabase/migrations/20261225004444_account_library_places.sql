-- Favourite training places, and the places and meeting points of the athlete's
-- own plans. Owner only like the rest of the library. Plans themselves still
-- hold no addresses, so a shared plan never reveals where someone trains.
ALTER TABLE public.athlth_account_library DROP CONSTRAINT athlth_account_library_kind_check;
ALTER TABLE public.athlth_account_library ADD CONSTRAINT athlth_account_library_kind_check
  CHECK (kind IN ('exercise','interval','running_workout','saved_workout','route','tools','training_place','plan_places'));
