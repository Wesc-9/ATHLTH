-- Train Together: whoever sends or changes the shared workout has approved what
-- they sent. Only the other athlete still has to approve. Additive: a trigger on
-- the draft, so earlier app versions get the same behaviour.

create function private.stamp_train_together_author_approval()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
begin
  -- A withdrawn invitation and a pending date proposal carry no approvals.
  if new.cancelled_at is not null or new.proposed_start is not null then
    return new;
  end if;

  if tg_op = 'INSERT' then
    -- Sending the invitation is the organizer's approval of it.
    new.owner_approved_revision := new.revision;
    return new;
  end if;

  if new.revision > old.revision then
    if old.proposed_start is not null then
      -- A date proposal was accepted. The organizer proposed or accepted it.
      new.owner_approved_revision := new.revision;
    elsif actor = new.owner_id then
      new.owner_approved_revision := new.revision;
    elsif actor = new.partner_id then
      new.partner_approved_revision := new.revision;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.stamp_train_together_author_approval() from public, anon, authenticated;

create trigger stamp_train_together_author_approval
before insert or update on public.social_workout_draft_lobbies
for each row execute function private.stamp_train_together_author_approval();
