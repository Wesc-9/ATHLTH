create table if not exists public.athlth_explore_account_state (
 user_id uuid primary key references auth.users(id) on delete cascade,
 preferences jsonb not null default '{}'::jsonb check (jsonb_typeof(preferences) = 'object' and octet_length(preferences::text) <= 262144),
 edited_at timestamptz not null default now()
);
alter table public.athlth_explore_account_state enable row level security;
revoke all on public.athlth_explore_account_state from public, anon, authenticated;
grant select, insert, update on public.athlth_explore_account_state to authenticated;
create policy explore_state_select_own on public.athlth_explore_account_state for select to authenticated using ((select auth.uid()) = user_id);
create policy explore_state_insert_own on public.athlth_explore_account_state for insert to authenticated with check ((select auth.uid()) = user_id);
create policy explore_state_update_own on public.athlth_explore_account_state for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
