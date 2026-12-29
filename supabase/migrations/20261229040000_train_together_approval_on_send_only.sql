-- Train Together: sending the invitation is the organizer's approval. Any later
-- change clears the approvals again, and each athlete approves manually.

create or replace function private.stamp_train_together_author_approval()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.cancelled_at is null and new.proposed_start is null then
    new.owner_approved_revision := new.revision;
  end if;
  return new;
end;
$$;
revoke all on function private.stamp_train_together_author_approval() from public, anon, authenticated;

drop trigger stamp_train_together_author_approval on public.social_workout_draft_lobbies;
create trigger stamp_train_together_author_approval
before insert on public.social_workout_draft_lobbies
for each row execute function private.stamp_train_together_author_approval();
