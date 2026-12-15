-- Disposable local database only. Synthetic identities; every write rolls back.
begin;
insert into auth.users(id) values
 ('21560000-0000-4000-8000-000000000001'),
 ('21560000-0000-4000-8000-000000000002'),
 ('21560000-0000-4000-8000-000000000003');
insert into public.profiles(id) values
 ('21560000-0000-4000-8000-000000000001'),
 ('21560000-0000-4000-8000-000000000002'),
 ('21560000-0000-4000-8000-000000000003')
on conflict(id) do nothing;
do $$ begin
 if has_function_privilege('anon','public.athlth_pt_badge(uuid)','execute')
 or has_function_privilege('anon','public.record_athlth_pt_rating(uuid,integer)','execute')
 or has_table_privilege('anon','public.athlth_pt_applications','select')
 then raise exception 'Anonymous PT access'; end if;
end $$;
set local role authenticated;
set local request.jwt.claim.sub='21560000-0000-4000-8000-000000000001';
insert into public.athlth_pt_applications(user_id,legal_name,issuer,qualification,country,
 credential_reference,qualification_date,age_confirmed,conduct_confirmed)
values(auth.uid(),'Synthetic applicant','Test issuer','Test qualification','Norway',
 'TEST-PT-001',current_date,true,true);
do $$ begin
 if not exists(select 1 from public.athlth_pt_applications where user_id=auth.uid() and status='pending')
 then raise exception 'Applicant cannot read own pending submission'; end if;
 if exists(select 1 from public.athlth_pt_badge(auth.uid()))
 then raise exception 'Pending applicant has verified badge'; end if;
 update public.athlth_pt_applications set identity_verified=true where user_id=auth.uid();
 if found then raise exception 'Applicant can verify own identity'; end if;
 begin
   perform public.record_athlth_pt_rating(auth.uid(),5);
   raise exception 'Self-rating accepted';
 exception when insufficient_privilege then null; end;
end $$;
set local request.jwt.claim.sub='21560000-0000-4000-8000-000000000002';
do $$ begin
 if exists(select 1 from public.athlth_pt_applications where user_id='21560000-0000-4000-8000-000000000001')
 then raise exception 'Private qualification evidence exposed'; end if;
 begin
   perform public.record_athlth_pt_rating('21560000-0000-4000-8000-000000000001',5);
   raise exception 'Unverified applicant can be rated';
 exception when insufficient_privilege then null; end;
 begin
   insert into public.athlth_pt_client_eligibility(trainer_id,client_id,verified_by)
   values('21560000-0000-4000-8000-000000000001',auth.uid(),auth.uid());
   raise exception 'Client can grant own eligibility';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
-- Trusted fixture review only. Production review is still governed by RLS.
update public.athlth_pt_applications set status='approved',identity_verified=true,
 issuer_verified=true,qualification_verified=true,
 reviewer_id='21560000-0000-4000-8000-000000000003',
 reviewer_notes='Synthetic review evidence',reviewed_at=now(),valid_until=current_date+30
 where user_id='21560000-0000-4000-8000-000000000001';
set local role authenticated;
set local request.jwt.claim.sub='21560000-0000-4000-8000-000000000001';
do $$ begin
 if not exists(select 1 from public.athlth_pt_badge(auth.uid()) where verified and rating_count=0)
 then raise exception 'Approved active applicant lacks badge'; end if;
end $$;
set local request.jwt.claim.sub='21560000-0000-4000-8000-000000000002';
do $$ begin
 begin
   perform public.record_athlth_pt_rating('21560000-0000-4000-8000-000000000001',5);
   raise exception 'Non-client rated approved PT';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
update public.athlth_pt_applications set valid_until=current_date-1
 where user_id='21560000-0000-4000-8000-000000000001';
set local role authenticated;
set local request.jwt.claim.sub='21560000-0000-4000-8000-000000000001';
do $$ begin
 if exists(select 1 from public.athlth_pt_badge(auth.uid()))
 then raise exception 'Expired verification retains badge'; end if;
end $$;
reset role;
rollback;
