-- Publish RLS-protected proposals and reactions only. Score rows must
-- remain outside Realtime: their reveal depends on both submissions.
do $realtime$
declare rel text;
begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
  foreach rel in array array['shared_workout_actions','workout_social_reactions'] loop
   if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime'
     and schemaname='public' and tablename=rel) then
    execute format('alter publication supabase_realtime add table public.%I',rel);
   end if;
  end loop;
 end if;
end
$realtime$;
