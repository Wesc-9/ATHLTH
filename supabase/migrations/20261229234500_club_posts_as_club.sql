-- The owner and admins can write a post as the club itself. The author is still
-- stored, so a report reaches the right person.
alter table public.community_group_announcements add column if not exists as_club boolean not null default false;

drop policy if exists group_announcements_insert_publishers on public.community_group_announcements;
create policy group_announcements_insert_publishers on public.community_group_announcements
for insert to authenticated
with check (
  author_id = (select auth.uid())
  and private.can_publish_community_group_update(group_id)
  and (not as_club or private.can_manage_community_group(group_id)));

do $$
declare
  definition text;
  changed text;
begin
  -- The log names the club, not the person.
  definition := pg_catalog.pg_get_functiondef('public.log_community_group_activity()'::regprocedure);
  changed := replace(definition, $a$    v_headline := 'New group update';
$a$, $b$    v_headline := 'New group update';
    if new.as_club then
      v_actor_id := null;
      v_headline := 'New club post';
    end if;
$b$);
  if changed = definition then raise exception 'Unexpected activity log'; end if;
  execute changed;

  -- So does the notice to someone who is mentioned.
  definition := pg_catalog.pg_get_functiondef('private.after_community_group_announcement_notify()'::regprocedure);
  changed := replace(definition, $a$'@' || coalesce(author_label, 'A Club member') ||$a$,
    $b$case when new.as_club then coalesce(group_name, 'A Club') else '@' || coalesce(author_label, 'A Club member') end ||$b$);
  if changed = definition then raise exception 'Unexpected post notice'; end if;
  execute changed;
end $$;
