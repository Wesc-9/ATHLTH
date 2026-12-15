
create function public.record_athlth_marketplace_interaction_v2(p_source text,p_id uuid,p_rating integer default null,p_download boolean default false,p_revision integer default null)
returns void language plpgsql security invoker set search_path=''
as $$
declare actual_revision integer;
begin
 if not private.athlth_marketplace_can_interact(p_source,p_id) or
    (p_rating is not null and p_rating not between 1 and 5) or
    (p_rating is null and not coalesce(p_download,false)) then
  raise exception 'Marketplace interaction not permitted' using errcode='42501';
 end if;
 if p_source='publication' and p_download then
   select x.revision into actual_revision from public.athlth_library_publications x where x.id=p_id;
   if p_revision is null or p_revision<1 or p_revision>actual_revision or actual_revision is null then
    raise exception 'Publication revision unavailable' using errcode='22023';
   end if;
 else
   p_revision=null;
 end if;
 insert into public.athlth_marketplace_interactions as i(source_type,item_id,user_id,rating,downloaded,downloaded_revision)
 values(p_source,p_id,(select auth.uid()),p_rating,coalesce(p_download,false),p_revision)
 on conflict(source_type,item_id,user_id) do update
 set rating=coalesce(excluded.rating,i.rating),downloaded=i.downloaded or excluded.downloaded,
 downloaded_revision=greatest(excluded.downloaded_revision,i.downloaded_revision);
end;
$$;
revoke all on function public.record_athlth_marketplace_interaction_v2(text,uuid,integer,boolean,integer) from public,anon;
grant execute on function public.record_athlth_marketplace_interaction_v2(text,uuid,integer,boolean,integer) to authenticated;
