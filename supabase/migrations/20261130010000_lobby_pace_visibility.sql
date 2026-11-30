-- Keep existing shared targets visible, but never reveal an old hidden goal
-- without an explicit new visibility choice by its owner.
alter table public.social_workout_lobby_pace_options
  drop constraint social_workout_lobby_pace_options_mode_check,
  add constraint social_workout_lobby_pace_options_mode_check
  check (mode in ('shared','hidden','open','none'));

alter table public.social_workout_lobby_pace_goals
  add column visibility text not null default 'visible'
    check (visibility in ('visible','after_finish','private'));

update public.social_workout_lobby_pace_goals g set visibility = 'private'
where g.choice = 'hidden' or exists (
  select 1 from public.social_workout_lobby_pace_options o
  where o.source_workout_id = g.source_workout_id and o.mode = 'hidden'
);

drop policy lobby_pace_members_read on public.social_workout_lobby_pace_goals;
create policy lobby_pace_members_read on public.social_workout_lobby_pace_goals
for select to authenticated using (
  exists (select 1 from public.social_workout_draft_lobbies d
    where d.source_workout_id = social_workout_lobby_pace_goals.source_workout_id
      and (select auth.uid()) in (d.owner_id,d.partner_id)
      and social_workout_lobby_pace_goals.user_id in (d.owner_id,d.partner_id)
      and d.cancelled_at is null
      and (
        social_workout_lobby_pace_goals.user_id = (select auth.uid())
        or (
          social_workout_lobby_pace_goals.visibility = 'visible'
          and social_workout_lobby_pace_goals.choice <> 'hidden'
          and not exists (select 1 from public.social_workout_lobby_pace_options o
            where o.source_workout_id = d.source_workout_id and o.mode in ('hidden','none'))
        )
        or (
          social_workout_lobby_pace_goals.visibility = 'after_finish'
          and exists (
            select 1 from public.social_workout_sessions s
            join public.social_workout_participants a on a.session_id = s.id and a.user_id = d.owner_id
            join public.social_workout_participants b on b.session_id = s.id and b.user_id = d.partner_id
            where s.source_workout_id = d.source_workout_id and s.creator_id = d.owner_id
              and s.status = 'completed'
              and a.workout_finished_at is not null and b.workout_finished_at is not null
          )
        )
      )
  )
);
