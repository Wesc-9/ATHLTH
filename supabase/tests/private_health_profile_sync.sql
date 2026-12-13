-- Run on staging in a transaction. Synthetic identities only; never read real health profiles.
begin;
insert into auth.users (id, aud, role, email, created_at, updated_at)
values ('f40d9f53-5bea-45fa-8db5-c24f81f26ff1','authenticated','authenticated','health-profile-sync-test-a@example.invalid',now(),now()),
       ('f40d9f53-5bea-45fa-8db5-c24f81f26ff2','authenticated','authenticated','health-profile-sync-test-b@example.invalid',now(),now());
set local role authenticated;
select set_config('request.jwt.claim.sub','f40d9f53-5bea-45fa-8db5-c24f81f26ff1',true);
select set_config('request.jwt.claims','{"sub":"f40d9f53-5bea-45fa-8db5-c24f81f26ff1","role":"authenticated","is_anonymous":false}',true);
do $$
declare token uuid := 'f40d9f53-5bea-45fa-8db5-c24f81f26ff3';
begin
  if public.change_health_profile_state('enable',0,token,'eyJtYXhpbXVtSGVhcnRSYXRlQlBNIjoxOTB9') <> 1 then raise exception 'enable failed'; end if;
  if public.change_health_profile_state('write',1,token,'e30=') <> 2 then raise exception 'write failed'; end if;
  begin
    perform public.change_health_profile_state('write',1,token,'e30=');
    raise exception 'stale revision accepted';
  exception when serialization_failure then null; end;
end $$;
select set_config('request.jwt.claim.sub','f40d9f53-5bea-45fa-8db5-c24f81f26ff2',true);
select set_config('request.jwt.claims','{"sub":"f40d9f53-5bea-45fa-8db5-c24f81f26ff2","role":"authenticated","is_anonymous":false}',true);
do $$ begin
  if exists(select 1 from public.health_profile_account_state) then raise exception 'cross-account data exposed'; end if;
  update public.health_profile_account_state set body_base64='e30=' where user_id='f40d9f53-5bea-45fa-8db5-c24f81f26ff1';
  if found then raise exception 'cross-account write'; end if;
end $$;
select set_config('request.jwt.claim.sub','f40d9f53-5bea-45fa-8db5-c24f81f26ff1',true);
select set_config('request.jwt.claims','{"sub":"f40d9f53-5bea-45fa-8db5-c24f81f26ff1","role":"authenticated","is_anonymous":false}',true);
do $$
declare token uuid := 'f40d9f53-5bea-45fa-8db5-c24f81f26ff3';
begin
  if public.change_health_profile_state('revoke',2,token,null) <> 3 then raise exception 'revoke failed'; end if;
  if exists(select 1 from public.health_profile_account_state where body_base64 is not null or consent_id is not null) then raise exception 'payload remains'; end if;
  begin
    perform public.change_health_profile_state('write',3,token,'e30=');
    raise exception 'revoked generation accepted';
  exception when serialization_failure then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin
    perform 1 from public.health_profile_account_state;
    raise exception 'anonymous table accessible';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
