
create function public.record_athlth_pt_rating(p_trainer uuid,p_stars integer)
returns void language plpgsql security invoker set search_path=''
as $$
begin
 if (select auth.uid()) is null or p_trainer=(select auth.uid()) or p_stars not between 1 and 5
 or not exists(select 1 from public.athlth_pt_badge(p_trainer))
 or not exists(select 1 from public.athlth_pt_client_eligibility e where e.trainer_id=p_trainer and e.client_id=(select auth.uid()))
 then raise exception 'PT rating not permitted' using errcode='42501'; end if;
 insert into public.athlth_pt_ratings(trainer_id,client_id,stars) values(p_trainer,(select auth.uid()),p_stars)
 on conflict(trainer_id,client_id) do update set stars=excluded.stars;
end $$;
revoke all on function public.record_athlth_pt_rating(uuid,integer) from public,anon;
grant execute on function public.record_athlth_pt_rating(uuid,integer) to authenticated;
