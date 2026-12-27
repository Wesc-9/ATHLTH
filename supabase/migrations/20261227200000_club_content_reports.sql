-- Members can report Club posts, comments, chat messages and Clubs. Only
-- ATHLTH administrators see the reports. No client has direct table access.

create table if not exists public.community_content_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  group_id uuid references public.community_groups(id) on delete set null,
  target_type text not null check (target_type in ('club','post','comment','message')),
  target_id uuid not null,
  target_user_id uuid references auth.users(id) on delete set null,
  reason text not null check (reason in ('spam','harassment','impersonation','unsafe_content','other')),
  details text check (details is null or char_length(details) <= 1000),
  club_name text not null default '',
  snapshot text not null default '',
  image_url text,
  status text not null default 'new' check (status in ('new','removed','dismissed')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id) on delete set null,
  unique (reporter_id, target_type, target_id)
);
create index if not exists community_content_reports_open_idx
  on public.community_content_reports(created_at desc) where status = 'new';
create index if not exists community_content_reports_group_idx
  on public.community_content_reports(group_id);

alter table public.community_content_reports enable row level security;
revoke all on table public.community_content_reports from public, anon, authenticated;

create or replace function public.athlth_report_club_content(
  p_group_id uuid,
  p_target_type text,
  p_target_id uuid,
  p_reason text,
  p_details text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  club public.community_groups%rowtype;
  member boolean;
  author uuid;
  body text;
  picture text;
  first_report boolean;
  report_id uuid;
begin
  if actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select g.* into club from public.community_groups g where g.id = p_group_id;
  if not found then
    raise exception 'This content is not available';
  end if;
  member := private.is_community_group_member(p_group_id, actor);

  if p_target_type = 'club' then
    if p_target_id <> p_group_id or not (
      member or club.visibility = 'public' or exists (
        select 1 from public.community_group_invites i
         where i.group_id = p_group_id and i.user_id = actor and i.status = 'pending')
    ) then
      raise exception 'This content is not available';
    end if;
    author := club.creator_id;
    body := club.name || coalesce(E'\n' || club.summary, '');
    picture := club.image_url;
  else
    if not member then
      raise exception 'This content is not available';
    end if;
    if p_target_type = 'post' then
      select a.author_id, a.body into author, body
        from public.community_group_announcements a
       where a.id = p_target_id and a.group_id = p_group_id;
    elsif p_target_type = 'comment' then
      select c.author_id, c.body into author, body
        from public.community_group_content_comments c
       where c.id = p_target_id and c.group_id = p_group_id;
    elsif p_target_type = 'message' then
      select m.sender_id, m.body, m.image_url into author, body, picture
        from public.community_group_messages m
       where m.id = p_target_id and m.group_id = p_group_id and m.deleted_at is null;
    else
      raise exception 'This content is not available';
    end if;
    if author is null then
      raise exception 'This content is not available';
    end if;
  end if;

  if author = actor then
    raise exception 'You cannot report your own content';
  end if;
  if (select count(*) from public.community_content_reports r
       where r.reporter_id = actor and r.created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many reports today';
  end if;

  first_report := not exists (
    select 1 from public.community_content_reports r
     where r.target_type = p_target_type and r.target_id = p_target_id and r.status = 'new');

  insert into public.community_content_reports(
    reporter_id, group_id, target_type, target_id, target_user_id,
    reason, details, club_name, snapshot, image_url
  )
  values (
    actor, p_group_id, p_target_type, p_target_id, author,
    p_reason, nullif(left(btrim(coalesce(p_details, '')), 1000), ''),
    club.name, left(coalesce(body, ''), 2000), picture
  )
  on conflict (reporter_id, target_type, target_id) do nothing
  returning id into report_id;

  -- One notification per reported item, not one per reporter.
  if report_id is not null and first_report then
    insert into public.social_inbox_events(
      recipient_id, actor_id, kind, title, message, entity_type, entity_id, group_id
    )
    select ar.user_id, actor, 'group_update', 'Content report',
           club.name || ': review it in the admin centre.',
           'community_content_report', report_id, p_group_id
      from public.account_roles ar
     where ar.role in ('admin','owner') and ar.user_id <> actor;
  end if;
end;
$$;

create or replace function public.athlth_admin_content_reports()
returns table (
  id uuid,
  created_at timestamptz,
  target_type text,
  reason text,
  details text,
  club_name text,
  snapshot text,
  image_url text,
  status text,
  reporter_username text,
  author_username text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not private.is_app_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  return query
    select r.id, r.created_at, r.target_type, r.reason, r.details, r.club_name,
           r.snapshot, r.image_url, r.status, reporter.username::text, author.username::text
      from public.community_content_reports r
      left join public.profiles reporter on reporter.id = r.reporter_id
      left join public.profiles author on author.id = r.target_user_id
     order by (r.status = 'new') desc, r.created_at desc
     limit 200;
end;
$$;

create or replace function public.athlth_admin_resolve_content_report(
  p_report_id uuid,
  p_remove boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  report public.community_content_reports%rowtype;
begin
  if not private.is_app_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  select r.* into report from public.community_content_reports r
   where r.id = p_report_id for update;
  if not found then
    raise exception 'Report not found';
  end if;

  if coalesce(p_remove, false) then
    if report.target_type = 'post' then
      delete from public.community_group_announcements a where a.id = report.target_id;
    elsif report.target_type = 'comment' then
      delete from public.community_group_content_comments c where c.id = report.target_id;
    elsif report.target_type = 'message' then
      delete from public.community_group_messages m where m.id = report.target_id;
    else
      -- A Club is hidden rather than deleted, so members keep their history.
      update public.community_groups g set visibility = 'private', updated_at = now()
       where g.id = report.target_id;
    end if;
  end if;

  update public.community_content_reports r
     set status = case when coalesce(p_remove, false) then 'removed' else 'dismissed' end,
         resolved_at = now(), resolved_by = auth.uid()
   where r.target_type = report.target_type and r.target_id = report.target_id
     and r.status = 'new';
end;
$$;

revoke all on function public.athlth_report_club_content(uuid, text, uuid, text, text) from public, anon;
revoke all on function public.athlth_admin_content_reports() from public, anon;
revoke all on function public.athlth_admin_resolve_content_report(uuid, boolean) from public, anon;
grant execute on function public.athlth_report_club_content(uuid, text, uuid, text, text) to authenticated;
grant execute on function public.athlth_admin_content_reports() to authenticated;
grant execute on function public.athlth_admin_resolve_content_report(uuid, boolean) to authenticated;
