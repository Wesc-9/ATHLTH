create table if not exists public.athlth_support_reports (
 id uuid primary key default gen_random_uuid(),
 user_id uuid references auth.users(id) on delete cascade,
 request_id uuid not null,
 created_at timestamptz not null default now(),
 kind text not null check (kind in ('feedback','crash','performance')),
 subject text not null check (char_length(subject) between 4 and 120),
 message text not null check (char_length(message) between 12 and 5000),
 username text not null check (char_length(username)<=120),
 reply_email text,
 app_version text not null default '',
 build text not null default '',
 device text not null default '',
 os_version text not null default '',
 diagnostic text check (octet_length(diagnostic)<=65536),
 diagnostic_received_at timestamptz,
 status text not null default 'new' check (status in ('new','reviewing','resolved')),
 notification_status text not null default 'pending' check (notification_status in ('pending','accepted','failed','not_configured')),
 provider_id text,
 unique(user_id,request_id)
);
create index if not exists athlth_support_reports_created_idx on public.athlth_support_reports(created_at desc);
create index if not exists athlth_support_reports_user_idx on public.athlth_support_reports(user_id,created_at desc);
alter table public.athlth_support_reports enable row level security;
revoke all on public.athlth_support_reports from public, anon, authenticated;
grant select,insert,update,delete on public.athlth_support_reports to service_role;
select cron.schedule('athlth-support-report-retention','17 3 * * *', $$delete from public.athlth_support_reports where created_at < now()-interval '90 days'$$);
