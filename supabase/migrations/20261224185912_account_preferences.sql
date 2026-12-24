-- Choices that belong to the account instead of one phone. One row per choice,
-- readable and writable only by its owner, removed together with the account.
CREATE TABLE IF NOT EXISTS public.athlth_account_preferences (
  user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  key text NOT NULL CHECK (key ~ '^[A-Za-z0-9._-]{1,80}$'),
  value jsonb NOT NULL CHECK (pg_column_size(value) <= 65536),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, key)
);
ALTER TABLE public.athlth_account_preferences ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.athlth_account_preferences FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.athlth_account_preferences TO authenticated;

CREATE POLICY "owner reads preferences" ON public.athlth_account_preferences
  FOR SELECT TO authenticated USING ((select auth.uid()) = user_id);
CREATE POLICY "owner adds preferences" ON public.athlth_account_preferences
  FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) = user_id);
CREATE POLICY "owner changes preferences" ON public.athlth_account_preferences
  FOR UPDATE TO authenticated USING ((select auth.uid()) = user_id) WITH CHECK ((select auth.uid()) = user_id);
CREATE POLICY "owner removes preferences" ON public.athlth_account_preferences
  FOR DELETE TO authenticated USING ((select auth.uid()) = user_id);

-- The time comes from the server, and the number of choices has a ceiling.
CREATE OR REPLACE FUNCTION private.athlth_account_preferences_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
  NEW.updated_at := now();
  IF TG_OP = 'INSERT' AND (SELECT count(*) FROM public.athlth_account_preferences p WHERE p.user_id = NEW.user_id) >= 400 THEN
    RAISE EXCEPTION 'Too many account preferences';
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.athlth_account_preferences_guard() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER athlth_account_preferences_guard BEFORE INSERT OR UPDATE ON public.athlth_account_preferences
  FOR EACH ROW EXECUTE FUNCTION private.athlth_account_preferences_guard();
