-- The athlete's own exercises, running workouts, saved workouts, routes and
-- tools. One row per item, owner only, removed together with the account.
CREATE TABLE IF NOT EXISTS public.athlth_account_library (
  user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('exercise','running_workout','saved_workout','route','tools')),
  item_id uuid NOT NULL,
  body jsonb CHECK (body IS NULL OR octet_length(body::text) <= 6000000),
  previous_body jsonb,
  deleted boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (user_id, kind, item_id),
  CHECK (deleted OR body IS NOT NULL)
);
ALTER TABLE public.athlth_account_library ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.athlth_account_library FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.athlth_account_library TO authenticated;

CREATE POLICY "owner reads library" ON public.athlth_account_library
  FOR SELECT TO authenticated USING ((select auth.uid()) = user_id);
CREATE POLICY "owner adds to library" ON public.athlth_account_library
  FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) = user_id);
CREATE POLICY "owner changes library" ON public.athlth_account_library
  FOR UPDATE TO authenticated USING ((select auth.uid()) = user_id) WITH CHECK ((select auth.uid()) = user_id);

-- The server sets the time. The version before an edit is kept, so two phones
-- can never silently lose one another's work. A deleted item is really gone:
-- only its id stays, so that it does not return from another phone.
CREATE OR REPLACE FUNCTION private.athlth_account_library_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
  NEW.updated_at := clock_timestamp();
  NEW.previous_body := NULL;
  IF NEW.deleted THEN
    NEW.body := NULL;
  ELSIF TG_OP = 'UPDATE' THEN
    NEW.previous_body := CASE WHEN OLD.body IS DISTINCT FROM NEW.body THEN OLD.body ELSE OLD.previous_body END;
  END IF;
  IF TG_OP = 'INSERT' AND (SELECT count(*) FROM public.athlth_account_library l WHERE l.user_id = NEW.user_id) >= 20000 THEN
    RAISE EXCEPTION 'The account library is full';
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.athlth_account_library_guard() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER athlth_account_library_guard BEFORE INSERT OR UPDATE ON public.athlth_account_library
  FOR EACH ROW EXECUTE FUNCTION private.athlth_account_library_guard();

-- Pictures of own exercises. The first folder is the owner's id.
INSERT INTO storage.buckets (id, name, public, file_size_limit)
VALUES ('exercise-media', 'exercise-media', false, 10485760) ON CONFLICT (id) DO NOTHING;
CREATE POLICY "exercise media owner reads" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'exercise-media' AND (storage.foldername(name))[1] = (select auth.uid())::text);
CREATE POLICY "exercise media owner adds" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'exercise-media' AND (storage.foldername(name))[1] = (select auth.uid())::text);
CREATE POLICY "exercise media owner changes" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'exercise-media' AND (storage.foldername(name))[1] = (select auth.uid())::text)
  WITH CHECK (bucket_id = 'exercise-media' AND (storage.foldername(name))[1] = (select auth.uid())::text);
CREATE POLICY "exercise media owner removes" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'exercise-media' AND (storage.foldername(name))[1] = (select auth.uid())::text);
