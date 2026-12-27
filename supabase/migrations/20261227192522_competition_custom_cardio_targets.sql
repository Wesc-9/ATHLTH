-- A competition can use its own running and walking target. The target is
-- stored as an ordinary activity template, so publication, results and ranking
-- work exactly as for the preset targets. No existing rows are changed.
create table if not exists private.competition_cardio_target_creations (
  template_id uuid primary key references public.athlth_tournament_activity_templates(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table private.competition_cardio_target_creations enable row level security;
revoke all on table private.competition_cardio_target_creations from public, anon, authenticated;

create or replace function public.athlth_competition_cardio_target(
  p_activity text, p_treadmill boolean, p_metric text, p_target integer)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_slug text;
  v_title text;
  v_id uuid;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if p_activity is null or p_activity not in ('running','walking') or p_treadmill is null
     or p_metric is null or p_metric not in ('distance','duration') or p_target is null
     or (p_metric = 'distance' and p_target not between 50 and 100000)
     or (p_metric = 'duration' and p_target not between 30 and 36000)
  then raise exception 'Invalid cardio target'; end if;

  v_slug := 'custom-' || p_activity || '-' || case when p_treadmill then 'treadmill' else 'ordinary' end
            || '-' || p_metric || '-' || p_target;
  select id into v_id from public.athlth_tournament_activity_templates where slug = v_slug;
  if v_id is not null then return v_id; end if;

  if (select count(*) from private.competition_cardio_target_creations
      where user_id = auth.uid() and created_at > now() - interval '1 day') >= 50
  then raise exception 'Too many new targets today'; end if;

  v_title := case
      when p_activity = 'running' then 'Løping'
      else 'Gange' end
    || case when p_treadmill then ' på tredemølle' else '' end
    || ' · '
    || case
         when p_metric = 'distance' and p_target >= 1000
           then replace(trim_scale(round(p_target / 1000.0, 3))::text, '.', ',') || ' km'
         when p_metric = 'distance' then p_target::text || ' m'
         when p_target % 60 = 0 then (p_target / 60)::text || ' min'
         else p_target::text || ' sek' end;

  insert into public.athlth_tournament_activity_templates (slug, title, activity_type, metric, target_value, is_active)
  values (v_slug, v_title, p_activity, p_metric, p_target, true)
  on conflict (slug) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.athlth_tournament_activity_templates where slug = v_slug;
  else
    insert into private.competition_cardio_target_creations (template_id, user_id) values (v_id, auth.uid());
  end if;
  return v_id;
end
$function$;

revoke all on function public.athlth_competition_cardio_target(text, boolean, text, integer) from public, anon;
grant execute on function public.athlth_competition_cardio_target(text, boolean, text, integer) to authenticated;
