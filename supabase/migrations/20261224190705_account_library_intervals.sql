-- Intervals the athlete has saved as own exercises are part of the library too.
ALTER TABLE public.athlth_account_library DROP CONSTRAINT athlth_account_library_kind_check;
ALTER TABLE public.athlth_account_library ADD CONSTRAINT athlth_account_library_kind_check
  CHECK (kind IN ('exercise','interval','running_workout','saved_workout','route','tools'));
