insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('route-covers', 'route-covers', false, 8000000, array['image/jpeg'])
on conflict (id) do nothing;

create policy route_cover_read on storage.objects for select to authenticated
using (
  bucket_id = 'route-covers' and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or exists (
      select 1 from public.community_routes r
      where name = r.owner_id::text || '/' || r.id::text || '.jpg'
    )
  )
);

create policy route_cover_delete_owner on storage.objects for delete to authenticated
using (bucket_id = 'route-covers' and (storage.foldername(name))[1] = (select auth.uid())::text);
