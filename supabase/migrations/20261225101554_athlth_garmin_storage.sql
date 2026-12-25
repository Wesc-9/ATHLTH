-- Garmin Connect storage. The owner may read; only the server may write.
-- Everything is removed together with the account.

CREATE TABLE public.athlth_garmin_connections (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  garmin_user_id text NOT NULL UNIQUE CHECK (length(garmin_user_id) BETWEEN 1 AND 200),
  permissions text[] NOT NULL DEFAULT '{}',
  connected_at timestamptz NOT NULL DEFAULT now(),
  last_sync_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Only references to encrypted Vault secrets, never the tokens themselves.
CREATE TABLE private.athlth_garmin_credentials (
  user_id uuid PRIMARY KEY REFERENCES public.athlth_garmin_connections(user_id) ON DELETE CASCADE,
  access_secret_id uuid NOT NULL,
  refresh_secret_id uuid,
  access_expires_at timestamptz,
  refresh_expires_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.athlth_garmin_activities (
  user_id uuid NOT NULL REFERENCES public.athlth_garmin_connections(user_id) ON DELETE CASCADE,
  garmin_activity_id text NOT NULL CHECK (length(garmin_activity_id) BETWEEN 1 AND 200),
  activity_type text NOT NULL,
  device_model text,
  started_at timestamptz NOT NULL,
  utc_offset_seconds integer,
  duration_seconds double precision NOT NULL CHECK (duration_seconds > 0),
  elapsed_seconds double precision CHECK (elapsed_seconds >= duration_seconds),
  distance_meters double precision CHECK (distance_meters >= 0),
  elevation_gain_meters double precision CHECK (elevation_gain_meters >= 0),
  active_energy_kilocalories double precision CHECK (active_energy_kilocalories >= 0),
  average_heart_rate double precision CHECK (average_heart_rate > 0),
  maximum_heart_rate double precision CHECK (maximum_heart_rate > 0),
  route jsonb CHECK (route IS NULL OR octet_length(route::text) <= 6000000),
  splits jsonb CHECK (splits IS NULL OR octet_length(splits::text) <= 1000000),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, garmin_activity_id)
);
CREATE INDEX athlth_garmin_activities_recent ON public.athlth_garmin_activities (user_id, started_at DESC);

CREATE TABLE public.athlth_garmin_daily_metrics (
  user_id uuid NOT NULL REFERENCES public.athlth_garmin_connections(user_id) ON DELETE CASCADE,
  day date NOT NULL,
  steps integer CHECK (steps >= 0),
  active_energy_kilocalories double precision CHECK (active_energy_kilocalories >= 0),
  resting_heart_rate double precision CHECK (resting_heart_rate > 0),
  overnight_hrv_milliseconds double precision CHECK (overnight_hrv_milliseconds >= 0),
  sleep_seconds integer CHECK (sleep_seconds BETWEEN 0 AND 172800),
  sleep_stages jsonb CHECK (sleep_stages IS NULL OR octet_length(sleep_stages::text) <= 200000),
  average_stress double precision CHECK (average_stress BETWEEN 0 AND 100),
  body_battery_high integer CHECK (body_battery_high BETWEEN 0 AND 100),
  body_battery_low integer CHECK (body_battery_low BETWEEN 0 AND 100),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, day)
);

ALTER TABLE public.athlth_garmin_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.athlth_garmin_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.athlth_garmin_daily_metrics ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.athlth_garmin_credentials ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.athlth_garmin_connections, public.athlth_garmin_activities,
  public.athlth_garmin_daily_metrics FROM PUBLIC, anon, authenticated;
REVOKE ALL ON private.athlth_garmin_credentials FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.athlth_garmin_connections, public.athlth_garmin_activities,
  public.athlth_garmin_daily_metrics TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.athlth_garmin_connections,
  public.athlth_garmin_activities, public.athlth_garmin_daily_metrics TO service_role;

CREATE POLICY "owner reads garmin connection" ON public.athlth_garmin_connections
  FOR SELECT TO authenticated USING ((select auth.uid()) = user_id);
CREATE POLICY "owner reads garmin activities" ON public.athlth_garmin_activities
  FOR SELECT TO authenticated USING ((select auth.uid()) = user_id);
CREATE POLICY "owner reads garmin daily metrics" ON public.athlth_garmin_daily_metrics
  FOR SELECT TO authenticated USING ((select auth.uid()) = user_id);

CREATE TRIGGER athlth_garmin_connections_updated BEFORE UPDATE ON public.athlth_garmin_connections
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER athlth_garmin_activities_updated BEFORE UPDATE ON public.athlth_garmin_activities
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER athlth_garmin_daily_metrics_updated BEFORE UPDATE ON public.athlth_garmin_daily_metrics
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Removing a connection or account also removes the encrypted tokens.
CREATE FUNCTION private.athlth_garmin_remove_secrets()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
  DELETE FROM vault.secrets WHERE id IN (OLD.access_secret_id, OLD.refresh_secret_id);
  RETURN OLD;
END
$function$;
REVOKE ALL ON FUNCTION private.athlth_garmin_remove_secrets() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER athlth_garmin_remove_secrets AFTER DELETE ON private.athlth_garmin_credentials
  FOR EACH ROW EXECUTE FUNCTION private.athlth_garmin_remove_secrets();

CREATE FUNCTION public.athlth_garmin_save_connection(
  p_user_id uuid, p_garmin_user_id text, p_permissions text[], p_access_token text,
  p_refresh_token text DEFAULT NULL, p_access_expires_at timestamptz DEFAULT NULL,
  p_refresh_expires_at timestamptz DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  existing_garmin_id text;
  saved private.athlth_garmin_credentials%ROWTYPE;
BEGIN
  IF coalesce(p_access_token, '') = '' THEN RAISE EXCEPTION 'Missing access token'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('garmin:' || p_user_id::text, 0));

  -- A different Garmin account must never be mixed with the earlier one's data.
  SELECT garmin_user_id INTO existing_garmin_id FROM public.athlth_garmin_connections WHERE user_id = p_user_id;
  IF existing_garmin_id IS NOT NULL AND existing_garmin_id <> p_garmin_user_id THEN
    RAISE EXCEPTION 'Another Garmin account is connected. Disconnect it first.';
  END IF;

  INSERT INTO public.athlth_garmin_connections (user_id, garmin_user_id, permissions)
  VALUES (p_user_id, p_garmin_user_id, coalesce(p_permissions, '{}'))
  ON CONFLICT (user_id) DO UPDATE SET permissions = EXCLUDED.permissions;

  SELECT * INTO saved FROM private.athlth_garmin_credentials WHERE user_id = p_user_id;
  IF saved.user_id IS NULL THEN
    INSERT INTO private.athlth_garmin_credentials
      (user_id, access_secret_id, refresh_secret_id, access_expires_at, refresh_expires_at)
    VALUES (p_user_id, vault.create_secret(p_access_token),
      CASE WHEN p_refresh_token IS NOT NULL THEN vault.create_secret(p_refresh_token) END,
      p_access_expires_at, p_refresh_expires_at);
  ELSE
    PERFORM vault.update_secret(saved.access_secret_id, p_access_token);
    IF p_refresh_token IS NOT NULL THEN
      IF saved.refresh_secret_id IS NULL THEN
        saved.refresh_secret_id := vault.create_secret(p_refresh_token);
      ELSE
        PERFORM vault.update_secret(saved.refresh_secret_id, p_refresh_token);
      END IF;
    END IF;
    UPDATE private.athlth_garmin_credentials SET
      refresh_secret_id = saved.refresh_secret_id,
      access_expires_at = p_access_expires_at,
      refresh_expires_at = CASE WHEN p_refresh_token IS NULL THEN refresh_expires_at ELSE p_refresh_expires_at END,
      updated_at = now()
    WHERE user_id = p_user_id;
  END IF;
END
$function$;

CREATE FUNCTION public.athlth_garmin_read_credentials(p_user_id uuid)
RETURNS TABLE (access_token text, refresh_token text, access_expires_at timestamptz, refresh_expires_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT a.decrypted_secret, r.decrypted_secret, c.access_expires_at, c.refresh_expires_at
  FROM private.athlth_garmin_credentials c
  JOIN vault.decrypted_secrets a ON a.id = c.access_secret_id
  LEFT JOIN vault.decrypted_secrets r ON r.id = c.refresh_secret_id
  WHERE c.user_id = p_user_id
$function$;

-- The server revokes access at Garmin first, then calls this.
-- Deletes the tokens and all Garmin data for the account.
CREATE FUNCTION public.athlth_garmin_disconnect(p_user_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO ''
AS $function$
  DELETE FROM public.athlth_garmin_connections WHERE user_id = p_user_id
$function$;

REVOKE ALL ON FUNCTION public.athlth_garmin_save_connection(uuid, text, text[], text, text, timestamptz, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.athlth_garmin_read_credentials(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.athlth_garmin_disconnect(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.athlth_garmin_save_connection(uuid, text, text[], text, text, timestamptz, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.athlth_garmin_read_credentials(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.athlth_garmin_disconnect(uuid) TO service_role;