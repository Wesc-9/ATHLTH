
-- Keep pending review material accessible only in the review console.
create function public.athlth_marketplace_review_queue()
returns table(source_type text,item_id uuid,owner_id uuid,revision integer,status text,content_text text)
language sql stable security invoker set search_path=''
as $$ select v.source_type,v.item_id,v.owner_id,v.revision,v.status,v.content::text
from public.athlth_marketplace_review_versions v
where (select private.is_app_admin()) and v.status='pending' order by v.created_at limit 100 $$;
revoke all on function public.athlth_marketplace_review_queue() from public,anon;
grant execute on function public.athlth_marketplace_review_queue() to authenticated;

-- Only the already deployed public-image moderation endpoint (service role)
-- may write to buckets it supports. Existing owner delete and read policies remain.
create policy moderated_image_insert_guard on storage.objects as restrictive for insert to authenticated,anon
 with check(bucket_id not in ('profile-avatars','profile-gear','community-group-images','community-content-images','workout-media','route-covers'));
create policy moderated_image_update_guard on storage.objects as restrictive for update to authenticated,anon
 using(bucket_id not in ('profile-avatars','profile-gear','community-group-images','community-content-images','workout-media','route-covers'))
 with check(bucket_id not in ('profile-avatars','profile-gear','community-group-images','community-content-images','workout-media','route-covers'));

-- An in-app marketplace share contains only an opaque reference, never a
-- frozen copy of a friends-only payload or unmoderated content.
alter table public.direct_messages drop constraint direct_messages_attachment_kind_check;
alter table public.direct_messages add constraint direct_messages_attachment_kind_check
 check(attachment_kind is null or attachment_kind in ('workout','training_plan','exercise','running_workout','route','challenge','marketplace'));
create function private.guard_marketplace_message_reference()
returns trigger language plpgsql security definer set search_path=''
as $$
declare ref jsonb; src text; item uuid; author uuid; vis text; rev integer;
begin
 if new.attachment_kind is distinct from 'marketplace' then return new; end if;
 if (select auth.uid()) is null or new.sender_id<>(select auth.uid()) then raise exception 'Invalid sender'; end if;
 ref=new.attachment_payload::jsonb;
 src=ref->>'sourceType'; item=(ref->>'itemID')::uuid;
 select x.owner_id,x.visibility,x.review_version into author,vis,rev from (
  select creator_id as owner_id,visibility,review_version from public.exercise_marketplace where src='exercise' and id=item
  union all select owner_id,visibility,review_version from public.athlth_library_publications where src='publication' and id=item
  union all select owner_id,visibility,review_version from public.social_training_plans where src='social_plan' and id=item and copied_from_plan_id is null
  union all select owner_id,visibility,review_version from public.community_routes where src='community_route' and id=item and coalesce(lower(route_source),'') not in ('shared','community','catalog','public','discovery','public_trail')
 ) x;
 if author is null or vis not in ('public','friends') or not private.marketplace_revision_approved(src,item,rev)
 or private.athlth_marketplace_hidden(src,item) or private.is_blocked(author)
 or exists(select 1 from public.user_blocks b where (b.blocker_id=author and b.blocked_id=new.recipient_id) or (b.blocker_id=new.recipient_id and b.blocked_id=author))
 or (vis='friends' and author<>new.sender_id and not private.are_friends(author))
 or (vis='friends' and author<>new.recipient_id and not (
 exists(select 1 from public.profile_follows f where f.follower_id=author and f.following_id=new.recipient_id)
 and exists(select 1 from public.profile_follows f where f.follower_id=new.recipient_id and f.following_id=author)))
 then raise exception 'Recipient cannot access this marketplace item' using errcode='42501'; end if;
 new.attachment_payload=jsonb_build_object('sourceType',src,'itemID',item)::text;
 new.attachment_title='ATHLTH Markedsplass';
 new.attachment_subtitle=null;
 new.source_object_id=item;
 new.source_owner_id=author;
 new.share_version=1;
 return new;
end $$;
create trigger zz_guard_marketplace_message before insert on public.direct_messages for each row execute function private.guard_marketplace_message_reference();
