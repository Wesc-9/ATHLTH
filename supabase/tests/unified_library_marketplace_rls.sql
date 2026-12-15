-- Disposable local Supabase only. Every fixture is rolled back.
begin;
insert into auth.users(id) values
 ('21550000-0000-4000-8000-000000000001'),
 ('21550000-0000-4000-8000-000000000002');
insert into public.profiles(id) values
 ('21550000-0000-4000-8000-000000000001'),
 ('21550000-0000-4000-8000-000000000002')
on conflict(id) do nothing;

insert into public.athlth_library_publications
(id,owner_id,source_id,kind,title,visibility,payload) values
 ('21550000-0000-4000-8000-000000000011','21550000-0000-4000-8000-000000000001',
  '21550000-0000-4000-8000-000000000021','workout','ZZ Marketplace fixture public','public','{}'),
 ('21550000-0000-4000-8000-000000000012','21550000-0000-4000-8000-000000000001',
  '21550000-0000-4000-8000-000000000022','recovery','ZZ Marketplace fixture friends','friends','{}');
insert into public.social_training_plans(id,owner_id,title,visibility,plan) values
 ('21550000-0000-4000-8000-000000000013','21550000-0000-4000-8000-000000000001',
  'ZZ Marketplace fixture private','private','{}');
insert into public.profile_follows(follower_id,following_id) values
 ('21550000-0000-4000-8000-000000000002','21550000-0000-4000-8000-000000000001');

-- Approve disposable fixtures before exercising the visibility policies.
update public.athlth_marketplace_review_versions set status='approved', reviewer_id='21550000-0000-4000-8000-000000000002', reviewed_at=now() where source_type='publication' and item_id in ('21550000-0000-4000-8000-000000000011','21550000-0000-4000-8000-000000000012');

do $$ begin
 if has_function_privilege('anon','public.search_athlth_library_marketplace(text,text,text,integer)','execute')
 then raise exception 'Anonymous marketplace RPC access'; end if;
 if has_function_privilege('anon','public.search_athlth_library_marketplace_v6(text,text,text,integer,text,text,text,uuid,text,text,text,boolean,text,text,text,boolean,uuid,text)','execute')
 then raise exception 'Anonymous current marketplace RPC access'; end if;
 if has_table_privilege('anon','public.athlth_library_publications','select')
 then raise exception 'Anonymous payload access'; end if;
 if pg_get_function_result('public.search_athlth_library_marketplace(text,text,text,integer)'::regprocedure)
   ilike '%payload%' then raise exception 'Browse includes private-size payload'; end if;
end $$;

set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $$ begin
 if (select count(*) from public.search_athlth_library_marketplace('all','all','ZZ Marketplace fixture',0)) <> 1
 then raise exception 'One-way follower sees too much or too little'; end if;
 if exists(select 1 from public.athlth_library_publications where id='21550000-0000-4000-8000-000000000012')
 then raise exception 'One-way follower can fetch friend payload'; end if;
 if exists(select 1 from public.search_athlth_library_marketplace('recovery','all','ZZ Marketplace fixture',0))
 then raise exception 'Recovery leaked to one-way follower'; end if;
end $$;
reset role;
insert into public.profile_follows(follower_id,following_id) values
 ('21550000-0000-4000-8000-000000000001','21550000-0000-4000-8000-000000000002');
set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $$ begin
 if (select count(*) from public.search_athlth_library_marketplace('recovery','friends','ZZ Marketplace fixture',0)) <> 1
 then raise exception 'Mutual friend cannot discover recovery'; end if;
 if not exists(select 1 from public.athlth_library_publications where id='21550000-0000-4000-8000-000000000012')
 then raise exception 'Mutual friend cannot fetch recovery payload'; end if;
 if exists(select 1 from public.search_athlth_library_marketplace('plan','all','ZZ Marketplace fixture',0))
 then raise exception 'Private plan leaked'; end if;
 if exists(select 1 from public.search_athlth_library_marketplace('workout','friends','ZZ Marketplace fixture',0))
 then raise exception 'Public workout appeared in friends-only scope'; end if;
end $$;
reset role;
delete from public.profile_follows where follower_id='21550000-0000-4000-8000-000000000001'
 and following_id='21550000-0000-4000-8000-000000000002';
set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $$ begin
 if exists(select 1 from public.search_athlth_library_marketplace('recovery','all','ZZ Marketplace fixture',0))
 or exists(select 1 from public.athlth_library_publications where id='21550000-0000-4000-8000-000000000012')
 then raise exception 'Revoked friendship retains recovery access'; end if;
end $$;
reset role;
-- The filter follows the imported exercise revision, independently of ratings.
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000001';
update public.profiles set username='athlthfixture2155' where id=auth.uid();
insert into public.exercise_marketplace(id,creator_id,creator_username,exercise_name,visibility)
values ('21550000-0000-4000-8000-000000000041',auth.uid(),'athlthfixture2155','ZZ exercise version fixture','public');
update public.exercise_marketplace set exercise_name='ZZ exercise version fixture two'
 where id='21550000-0000-4000-8000-000000000041';
update public.athlth_marketplace_review_versions set status='approved',
 reviewer_id='21550000-0000-4000-8000-000000000002', reviewed_at=now()
 where source_type='exercise' and item_id='21550000-0000-4000-8000-000000000041';
set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $exercise_test$
declare exercise_id uuid := '21550000-0000-4000-8000-000000000041';
begin
 perform public.record_athlth_marketplace_interaction_v2('exercise',exercise_id,null,true,1);
 perform public.record_athlth_marketplace_interaction_v2('exercise',exercise_id,4,false,null);
 if not exists(select 1 from public.search_athlth_library_marketplace_v6(
     p_kind=>'exercise',p_updates=>true,p_item=>exercise_id) where has_update and review_version=2)
 then raise exception 'Approved update missing after rating'; end if;
 perform public.record_athlth_marketplace_interaction_v2('exercise',exercise_id,null,true,2);
 if exists(select 1 from public.search_athlth_library_marketplace_v6(p_updates=>true,p_item=>exercise_id))
 then raise exception 'Latest version still has update'; end if;
 perform public.record_athlth_marketplace_interaction_v2('exercise',exercise_id,null,true,1);
 if not exists(select 1 from public.search_athlth_library_marketplace_v6(p_updates=>true,p_item=>exercise_id))
 then raise exception 'Older version did not restore the update'; end if;
end $exercise_test$;
reset role;
-- A fresh public edit needs review, including when the creator had earlier
-- approved versions. Do not expose the new revision to another account.
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000001';
update public.exercise_marketplace set exercise_name='ZZ exercise version pending three'
 where id='21550000-0000-4000-8000-000000000041';
set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $$ begin
 if exists(select 1 from public.search_athlth_library_marketplace_v6(
     p_item=>'21550000-0000-4000-8000-000000000041'))
 or exists(select 1 from public.exercise_marketplace where id='21550000-0000-4000-8000-000000000041')
 then raise exception 'Pending edit leaked'; end if;
end $$;
reset role;
update public.athlth_marketplace_review_versions set status='approved',
 reviewer_id='21550000-0000-4000-8000-000000000002', reviewed_at=now()
 where source_type='exercise' and item_id='21550000-0000-4000-8000-000000000041' and revision=3;
set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $$ begin
 if not exists(select 1 from public.search_athlth_library_marketplace_v6(
      p_item=>'21550000-0000-4000-8000-000000000041') where review_version=3)
 then raise exception 'Approved exercise not discoverable'; end if;
 begin
   perform public.record_athlth_marketplace_interaction_v2('exercise',
       '21550000-0000-4000-8000-000000000041',null,true,999);
   raise exception 'Unknown exercise revision accepted';
 exception when invalid_parameter_value then null; end;
end $$;
reset role;
insert into public.user_blocks(blocker_id,blocked_id) values
 ('21550000-0000-4000-8000-000000000002','21550000-0000-4000-8000-000000000001');
set local role authenticated;
set local request.jwt.claim.sub='21550000-0000-4000-8000-000000000002';
do $$ begin
 if exists(select 1 from public.search_athlth_library_marketplace_v6(
    p_creator=>'21550000-0000-4000-8000-000000000001'))
 or exists(select 1 from public.exercise_marketplace where id='21550000-0000-4000-8000-000000000041')
 or exists(select 1 from public.athlth_library_publications where id='21550000-0000-4000-8000-000000000011')
 then raise exception 'Blocked creator content still accessible'; end if;
 begin
   perform public.record_athlth_marketplace_interaction_v2('exercise',
     '21550000-0000-4000-8000-000000000041',5,false,null);
   raise exception 'Blocked creator interaction accepted';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
