-- Private, explicitly opted-in health profile; separate from training backup and AI consent.
create table public.health_profile_account_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  revision bigint not null check (revision > 0),
  consent_id uuid,
  consent_version integer not null default 1 check (consent_version = 1),
  body_base64 text,
  updated_at timestamptz not null default now(),
  check ((consent_id is null and body_base64 is null) or
         (consent_id is not null and body_base64 is not null and
          octet_length(body_base64) between 1 and 16384))
);
alter table public.health_profile_account_state enable row level security;
alter table public.health_profile_account_state force row level security;
revoke all on public.health_profile_account_state from public, anon, authenticated, service_role;
grant select, insert, update on public.health_profile_account_state to authenticated;
create policy health_profile_read_own on public.health_profile_account_state for select to authenticated
  using ((select auth.uid()) = user_id and coalesce((select auth.jwt())->>'is_anonymous','false') = 'false');
create policy health_profile_insert_own on public.health_profile_account_state for insert to authenticated
  with check ((select auth.uid()) = user_id and coalesce((select auth.jwt())->>'is_anonymous','false') = 'false');
create policy health_profile_update_own on public.health_profile_account_state for update to authenticated
  using ((select auth.uid()) = user_id and coalesce((select auth.jwt())->>'is_anonymous','false') = 'false')
  with check ((select auth.uid()) = user_id and coalesce((select auth.jwt())->>'is_anonymous','false') = 'false');

-- Revision compare-and-swap, plus a consent generation to reject stale devices.
-- Revocation clears the payload and leaves a data-free tombstone.
create function public.change_health_profile_state(
  p_action text, p_expected_revision bigint, p_consent_id uuid, p_body_base64 text
) returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  next_revision bigint;
  payload jsonb;
begin
  if actor is null or coalesce((select auth.jwt())->>'is_anonymous','false') <> 'false' then
    raise exception 'Authenticated account required' using errcode = '28000';
  end if;
  if p_action not in ('enable','write','revoke') or p_expected_revision is null or p_expected_revision < 0 or p_consent_id is null then
    raise exception 'Invalid health profile operation' using errcode = '22023';
  end if;
  if p_action <> 'revoke' then
    if p_body_base64 is null or octet_length(p_body_base64) not between 1 and 16384 then
      raise exception 'Invalid profile payload' using errcode = '22023';
    end if;
    payload := convert_from(decode(p_body_base64,'base64'),'UTF8')::jsonb;
    if jsonb_typeof(payload) <> 'object' or exists (
      select 1 from jsonb_object_keys(payload) as k(key)
      where key not in ('dateOfBirth','healthSex','weightKilograms','heightCentimeters',
         'maximumHeartRateBPM','maximumHeartRateIsEstimated','maximumHeartRateUsesWorkoutPeak',
         'maximumHeartRateWorkoutID','maximumHeartRateWorkoutDate')
    ) then raise exception 'Invalid profile fields' using errcode = '22023'; end if;
  elsif p_body_base64 is not null then
    raise exception 'Revocation cannot include health data' using errcode = '22023';
  end if;
  if p_action = 'enable' and p_expected_revision = 0 then
    insert into public.health_profile_account_state(user_id,revision,consent_id,body_base64)
      values(actor,1,p_consent_id,p_body_base64)
      on conflict(user_id) do nothing returning revision into next_revision;
  elsif p_action = 'enable' then
    update public.health_profile_account_state set revision=revision+1,consent_id=p_consent_id,
      body_base64=p_body_base64,updated_at=now()
      where user_id=actor and revision=p_expected_revision and consent_id is null
      returning revision into next_revision;
  elsif p_action = 'write' then
    update public.health_profile_account_state set revision=revision+1,body_base64=p_body_base64,updated_at=now()
      where user_id=actor and revision=p_expected_revision and consent_id=p_consent_id
      returning revision into next_revision;
  else
    update public.health_profile_account_state set revision=revision+1,consent_id=null,body_base64=null,updated_at=now()
      where user_id=actor and revision=p_expected_revision and consent_id=p_consent_id
      returning revision into next_revision;
  end if;
  if next_revision is null then raise exception 'health_profile_conflict' using errcode = '40001'; end if;
  return next_revision;
end $$;
revoke all on function public.change_health_profile_state(text,bigint,uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.change_health_profile_state(text,bigint,uuid,text) to authenticated;
