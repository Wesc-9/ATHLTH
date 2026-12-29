-- New profiles start as «Friends». Everyone can change it afterwards, and
-- profiles that already exist keep the choice they have.
-- They can still be found in search and be asked with a follow request.
alter table public.profile_social_settings
  alter column profile_visibility set default 'friends';

alter table public.social_profile_cards
  alter column profile_visibility set default 'friends';

create or replace function private.apply_profile_visibility_to_social_card()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
begin
  new.profile_visibility := coalesce(
    (select s.profile_visibility from public.profile_social_settings s where s.user_id = new.user_id),
    'friends'
  );
  return new;
end;
$$;

revoke all on function private.apply_profile_visibility_to_social_card()
from public, anon, authenticated;
