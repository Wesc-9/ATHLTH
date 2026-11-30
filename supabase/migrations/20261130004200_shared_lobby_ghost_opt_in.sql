-- Personal Ghost activation is opt-in and cannot exist without a valid target.
alter table public.social_workout_lobby_pace_goals
add column ghost_enabled boolean not null default false,
add constraint lobby_ghost_requires_pace check (not ghost_enabled or seconds_per_km is not null);
