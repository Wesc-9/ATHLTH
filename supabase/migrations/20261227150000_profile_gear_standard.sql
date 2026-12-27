-- The athlete's own standard per category: what a new workout starts with.
-- The running shoe default keeps its existing column on profile_gear_details.
alter table public.profile_gear
  add column if not exists is_standard boolean not null default false;

create unique index if not exists profile_gear_one_standard_per_category
  on public.profile_gear (user_id, category)
  where is_standard;
