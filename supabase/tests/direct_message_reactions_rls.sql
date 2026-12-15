begin;
-- Seed a message without emitting delivery notifications or requiring a
-- social graph fixture. The actual reaction functions run as authenticated.
insert into auth.users(id) values
 ('9d100000-0000-4000-8000-000000000001'),
 ('9d100000-0000-4000-8000-000000000002'),
 ('9d100000-0000-4000-8000-000000000003');
insert into public.direct_conversations(id,user_a,user_b,request_status,requested_by) values
 ('9d100000-0000-4000-8000-000000000010','9d100000-0000-4000-8000-000000000001','9d100000-0000-4000-8000-000000000002','accepted','9d100000-0000-4000-8000-000000000001');
set local session_replication_role=replica;
insert into public.direct_messages(id,conversation_id,sender_id,recipient_id,body) values
 ('9d100000-0000-4000-8000-000000000020','9d100000-0000-4000-8000-000000000010','9d100000-0000-4000-8000-000000000001','9d100000-0000-4000-8000-000000000002','Test');
set local session_replication_role=origin;
set local role authenticated;
set local request.jwt.claim.sub='9d100000-0000-4000-8000-000000000001';
do $$
declare m uuid:='9d100000-0000-4000-8000-000000000020'; r jsonb;
begin
 r:=public.athlth_set_direct_message_reaction(m,'💪');
 if jsonb_array_length(r)<>1 or r->0->>'emoji'<>'💪' then raise exception 'Reaction insert failed'; end if;
 r:=public.athlth_set_direct_message_reaction(m,'🔥');
 if jsonb_array_length(r)<>1 or r->0->>'emoji'<>'🔥' then raise exception 'Reaction replace failed'; end if;
 begin
  perform public.athlth_set_direct_message_reaction(m,'invalid');
  raise exception 'Invalid emoji accepted';
 exception when invalid_parameter_value then null; end;
end $$;
set local request.jwt.claim.sub='9d100000-0000-4000-8000-000000000002';
do $$
declare m uuid:='9d100000-0000-4000-8000-000000000020'; r jsonb;
begin
 r:=public.athlth_set_direct_message_reaction(m,'🔥');
 if jsonb_array_length(r)<>2 then raise exception 'Both reactions expected'; end if;
 r:=public.athlth_set_direct_message_reaction(m,null);
 if jsonb_array_length(r)<>1 then raise exception 'Only own reaction may be removed'; end if;
 if (select jsonb_array_length(reactions) from public.athlth_direct_messages_visible where id=m)<>1 then raise exception 'View missing reaction'; end if;
end $$;
set local request.jwt.claim.sub='9d100000-0000-4000-8000-000000000003';
do $$
declare m uuid:='9d100000-0000-4000-8000-000000000020';
begin
 if private.athlth_visible_direct_reactions(m)<>'[]'::jsonb then raise exception 'Foreign reactions leaked'; end if;
 begin
  perform public.athlth_set_direct_message_reaction(m,'❤️');
  raise exception 'Foreign reaction accepted';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if has_function_privilege('anon','public.athlth_set_direct_message_reaction(uuid,text)','EXECUTE') then raise exception 'Anon can react'; end if;
 if has_table_privilege('authenticated','private.athlth_direct_message_reactions','INSERT') then raise exception 'Raw reaction write exposed'; end if;
end $$;
rollback;
