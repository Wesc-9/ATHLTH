-- The original companion policies invoked a private helper whose EXECUTE
-- was revoked. Keep that unrestricted membership lookup private, and use
-- the caller-bound, block-aware predicate already granted to authenticated.
drop policy if exists social_workout_live_states_write on public.social_workout_live_states;
create policy social_workout_live_states_write on public.social_workout_live_states
 for insert to authenticated with check (
 user_id=(select auth.uid()) and private.shared_live_state_readable(session_id,user_id));
drop policy if exists social_workout_live_states_update on public.social_workout_live_states;
create policy social_workout_live_states_update on public.social_workout_live_states
 for update to authenticated using (
 user_id=(select auth.uid()) and private.shared_live_state_readable(session_id,user_id))
 with check(user_id=(select auth.uid()) and private.shared_live_state_readable(session_id,user_id));
drop policy if exists social_workout_messages_read on public.social_workout_messages;
create policy social_workout_messages_read on public.social_workout_messages
 for select to authenticated using(private.shared_live_state_readable(session_id,sender_id));
drop policy if exists social_workout_messages_insert on public.social_workout_messages;
create policy social_workout_messages_insert on public.social_workout_messages
 for insert to authenticated with check (
 sender_id=(select auth.uid()) and private.shared_live_state_readable(session_id,sender_id));
