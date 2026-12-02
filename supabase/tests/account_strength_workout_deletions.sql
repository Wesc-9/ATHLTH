-- Disposable database only; all synthetic fixtures roll back.
begin;
insert into auth.users(id) values
 ('19720000-0000-4000-8000-000000000001'),
 ('19720000-0000-4000-8000-000000000002');
set local role authenticated;
set local request.jwt.claim.sub='19720000-0000-4000-8000-000000000001';
insert into public.account_strength_workout_sync(user_id,workout_id,started_at,ended_at,document)
values(auth.uid(),'19720000-0000-4000-8000-000000000011',now(),now(),
 '{"id":"19720000-0000-4000-8000-000000000011","exercises":[]}');
insert into public.account_strength_workout_deletions(user_id,workout_id) values
 (auth.uid(),'19720000-0000-4000-8000-000000000011'),
 (auth.uid(),'19720000-0000-4000-8000-000000000012');
do $$
declare w uuid;
begin
 if (select count(*) from public.account_strength_workout_deletions) <> 2 then
    raise exception 'Owner cannot read deletion markers';
 end if;
 if exists(select 1 from public.account_strength_workout_sync) then
    raise exception 'Legacy read saw deleted workout';
 end if;
 foreach w in array array['19720000-0000-4000-8000-000000000011'::uuid,'19720000-0000-4000-8000-000000000012'::uuid] loop
    begin
      insert into public.account_strength_workout_sync(user_id,workout_id,started_at,ended_at,document)
      values(auth.uid(),w,now(),now(),jsonb_build_object('id',w::text,'exercises','[]'::jsonb));
      raise exception 'Stale workout reupload accepted';
    exception when unique_violation then null;
    end;
 end loop;
 begin
    insert into public.account_strength_workout_deletions(user_id,workout_id)
    values('19720000-0000-4000-8000-000000000002','19720000-0000-4000-8000-000000000011');
    raise exception 'Cross-account deletion allowed';
 exception when insufficient_privilege then null;
 end;
 begin
    delete from public.account_strength_workout_deletions;
    raise exception 'Deletion markers mutable';
 exception when insufficient_privilege then null;
 end;
end $$;
set local request.jwt.claim.sub='19720000-0000-4000-8000-000000000002';
do $$ begin
 if exists(select 1 from public.account_strength_workout_deletions) then
    raise exception 'Cross-account marker read';
 end if;
end $$;
-- Same workout UUID in another account is independent.
insert into public.account_strength_workout_sync(user_id,workout_id,started_at,ended_at,document)
values(auth.uid(),'19720000-0000-4000-8000-000000000011',now(),now(),
 '{"id":"19720000-0000-4000-8000-000000000011","exercises":[]}');
reset role;
do $$ begin
 if (select count(*) from public.account_strength_workout_sync
     where user_id='19720000-0000-4000-8000-000000000001' and document is null and deleted_at is not null) <> 2 then
    raise exception 'Training document not purged or ID not reserved';
 end if;
 if has_function_privilege('anon','private.reserve_deleted_strength_workout()','execute')
 or has_function_privilege('authenticated','private.reserve_deleted_strength_workout()','execute')
 or has_table_privilege('authenticated','public.account_strength_workout_sync','update')
 or has_table_privilege('authenticated','public.account_strength_workout_sync','delete') then
    raise exception 'Unexpected privilege';
 end if;
end $$;
rollback;
