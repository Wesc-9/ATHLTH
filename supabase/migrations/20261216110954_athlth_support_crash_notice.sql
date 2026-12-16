-- Preserve the current notification-kind contract, adding only crash reports.
do $$
declare current_check text;
begin
 select pg_get_expr(conbin,conrelid) into current_check
 from pg_constraint where conrelid='public.social_inbox_events'::regclass
 and conname='social_inbox_events_kind_check';
 if current_check is null then raise exception 'Missing inbox kind constraint'; end if;
 if position('support_crash_report' in current_check)=0 then
   alter table public.social_inbox_events drop constraint social_inbox_events_kind_check;
   execute format('alter table public.social_inbox_events add constraint social_inbox_events_kind_check check ((%s) or kind = %L)',current_check,'support_crash_report');
 end if;
end $$;
create or replace function private.athlth_support_crash_notice()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
 if new.kind <> 'crash' then return new; end if;
 insert into public.social_inbox_events(recipient_id,kind,title,message,entity_type,entity_id)
 select r.user_id,'support_crash_report','New ATHLTH crash report',
 'A crash report is available in Control Center.','support_report',new.id
 from public.account_roles r join public.profiles p on p.id=r.user_id
 where r.role in ('admin','owner') and not exists (
  select 1 from public.social_inbox_events e where e.recipient_id=r.user_id
  and e.kind='support_crash_report' and e.created_at>now()-interval '5 minutes'
 );
 return new;
exception when others then
 -- Notification delivery must never roll back a stored report.
 raise warning 'ATHLTH crash notice enqueue failed: %', SQLSTATE;
 return new;
end $$;
revoke all on function private.athlth_support_crash_notice() from public,anon,authenticated;
grant execute on function private.athlth_support_crash_notice() to service_role;
drop trigger if exists athlth_support_crash_notice on public.athlth_support_reports;
create trigger athlth_support_crash_notice after insert on public.athlth_support_reports for each row execute function private.athlth_support_crash_notice();
