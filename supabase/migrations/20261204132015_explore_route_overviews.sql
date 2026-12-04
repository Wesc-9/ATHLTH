create or replace function public.explore_route_overviews(
  p_south double precision, p_north double precision,
  p_west double precision default null, p_east double precision default null,
  p_limit integer default 100
)
returns setof jsonb
language sql stable security invoker set search_path = ''
as $$
  select jsonb_set(to_jsonb(r), '{coordinates}', coalesce(
    (select jsonb_agg(r.coordinates -> (
      case when n.count <= 160 then i
        else round(i::numeric * (n.count - 1) / 159)::integer end
    ) order by i)
    from generate_series(0, least(n.count,160)-1) as sample(i)), '[]'::jsonb
  )) || jsonb_build_object('preview_only', n.count > 160)
  from (
    select *
    from public.community_routes
    where (select auth.uid()) is not null
      and p_south between -90 and 90 and p_north between -90 and 90
      and p_south <= p_north
      and center_latitude between p_south and p_north
      and (p_west is null or center_longitude >= p_west)
      and (p_east is null or center_longitude <= p_east)
    order by created_at desc, id
    limit least(greatest(coalesce(p_limit,100),1),100)
  ) r
  cross join lateral (select case when jsonb_typeof(r.coordinates)='array'
    then jsonb_array_length(r.coordinates) else 0 end as count) n;
$$;
revoke execute on function public.explore_route_overviews(double precision,double precision,double precision,double precision,integer) from public, anon;
grant execute on function public.explore_route_overviews(double precision,double precision,double precision,double precision,integer) to authenticated;
