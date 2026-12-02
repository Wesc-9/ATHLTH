-- Preserve the original primary key as a tombstone, even when deletion
-- arrives before an older/offline device uploads the workout. Clear the
-- training document, never retain raw HealthKit identities or sensor data.
alter table public.account_strength_workout_sync add column deleted_at timestamptz;
alter table public.account_strength_workout_sync alter column document drop not null;
alter table public.account_strength_workout_sync add constraint account_strength_workout_deletion_shape check (
    (deleted_at is null and document is not null)
    or (deleted_at is not null and document is null
        and started_at = 'epoch'::timestamptz and ended_at = 'epoch'::timestamptz)
);
-- Existing clients still see only complete workout documents.
drop policy account_strength_workout_owner_read on public.account_strength_workout_sync;
create policy account_strength_workout_owner_read on public.account_strength_workout_sync
    for select to authenticated using (user_id = (select auth.uid()) and deleted_at is null);
drop policy account_strength_workout_owner_insert on public.account_strength_workout_sync;
create policy account_strength_workout_owner_insert on public.account_strength_workout_sync
    for insert to authenticated with check (user_id = (select auth.uid()) and deleted_at is null);

create table public.account_strength_workout_deletions (
    user_id uuid not null references auth.users(id) on delete cascade,
    workout_id uuid not null,
    created_at timestamptz not null default now(),
    primary key (user_id, workout_id)
);
alter table public.account_strength_workout_deletions enable row level security;
revoke all on public.account_strength_workout_deletions from public, anon, authenticated;
grant select on public.account_strength_workout_deletions to authenticated;
grant insert (user_id, workout_id) on public.account_strength_workout_deletions to authenticated;
create policy account_strength_deletions_owner_read on public.account_strength_workout_deletions
    for select to authenticated using (user_id = (select auth.uid()));
create policy account_strength_deletions_owner_insert on public.account_strength_workout_deletions
    for insert to authenticated with check (user_id = (select auth.uid()));

-- The private trigger alone may replace an immutable training document with
-- a tombstone. The same unique key serializes uploads and deletion, regardless
-- of their arrival order. No general UPDATE or DELETE is granted to clients.
create function private.reserve_deleted_strength_workout() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if auth.uid() is null or auth.uid() <> new.user_id then
        raise exception 'Not authorized to delete strength history' using errcode = '42501';
    end if;
    insert into public.account_strength_workout_sync
        (user_id, workout_id, started_at, ended_at, document, deleted_at)
    values (new.user_id, new.workout_id, 'epoch', 'epoch', null, new.created_at)
    on conflict (user_id, workout_id) do update set
        started_at = 'epoch', ended_at = 'epoch', document = null,
        deleted_at = excluded.deleted_at;
    return new;
end;
$$;
revoke all on function private.reserve_deleted_strength_workout() from public, anon, authenticated;
create trigger reserve_deleted_strength_workout
    after insert on public.account_strength_workout_deletions
    for each row execute function private.reserve_deleted_strength_workout();

comment on table public.account_strength_workout_deletions is
    'Owner-only durable deletion IDs; prevent stale client reuploads. Account deletion cascades.';
