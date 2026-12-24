-- Deviate Society: patrons can add up to 4 photos to a thought
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql. The website shows "Add a photo" to patrons as soon as this has run.

-- File names in the "thoughts" storage bucket, in the order they are shown. photo_path stays as the first of them.
alter table public.thoughts add column if not exists photos text[] not null default '{}';
update public.thoughts set photos = array[photo_path] where photo_path is not null and photos = '{}';

-- photos: true tells the website that this script has been run.
create or replace function public.thinking_me() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('role', case when is_admin then 'admin' else 'patron' end,
       'name', shown_name(id), 'photos', true) from patrons where id = my_patron_id()),
    jsonb_build_object('role', null))
$$;

-- One thought with its comments, as before, and now all its photos.
create or replace function public.get_thought(p_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', t.id, 'title', t.title, 'body', t.body, 'photos', to_jsonb(t.photos), 'photo_path', t.photo_path, 'photo_alt', t.photo_alt,
    'author', shown_name(t.patron_id), 'by_admin', p.is_admin, 'pinned', t.pinned,
    'published_at', t.published_at, 'edited', t.edited_at is not null,
    'mine', t.patron_id is not distinct from my_patron_id(),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'parent_id', c.parent_id, 'removed', c.removed_at is not null,
        'body', case when c.removed_at is null then c.body end,
        'author', case when c.removed_at is null then shown_name(c.patron_id) end,
        'by_admin', c.removed_at is null and cp.is_admin,
        'created_at', c.created_at, 'edited', c.edited_at is not null,
        'mine', c.patron_id is not distinct from my_patron_id()
      ) order by c.created_at, c.id)
      from thought_comments c join patrons cp on cp.id = c.patron_id
      where c.thought_id = t.id and (c.removed_at is null
        or exists (select 1 from thought_comments r where r.parent_id = c.id and r.removed_at is null))
    ), '[]'::jsonb))
  from thoughts t join patrons p on p.id = t.patron_id
  where t.id = p_id and t.removed_at is null and (t.published_at is not null or t.patron_id = my_patron_id())
$$;

-- Start something new, or edit your own. Only admins can keep drafts; what a patron writes is live at once.
drop function if exists public.save_thought(bigint, text, text, text, text, boolean);
create or replace function public.save_thought(p_id bigint, p_title text, p_body text,
  p_photo_path text default null, p_photo_alt text default null, p_publish boolean default true,
  p_photos text[] default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_admin boolean := is_admin();
  v_patron bigint := my_patron_id();
  v_title text := nullif(trim(coalesce(p_title, '')), '');
  v_body text := trim(coalesce(p_body, ''));
  v_alt text := nullif(trim(coalesce(p_photo_alt, '')), '');
  v_photos text[] := coalesce(p_photos, case when p_photo_path is not null then array[p_photo_path] end, '{}');
  v_id bigint;
begin
  if v_patron is null then raise exception 'Only patrons can start a conversation'; end if;
  if length(v_title) > 200 then raise exception 'Please keep the title under 200 characters'; end if;
  if length(v_body) > 100000 then raise exception 'This is too long to save'; end if;
  if v_body = '' and (p_publish or not v_admin) then raise exception 'Please write something first'; end if;
  if cardinality(v_photos) > 4 then raise exception 'Please add up to 4 photos'; end if;
  if exists (select 1 from unnest(v_photos) x where x is null or x !~ '^[0-9a-f-]{36}\.jpg$') then raise exception 'One of the photos could not be added. Please try again.'; end if;
  if not v_admin then p_publish := true; end if;

  if p_id is null then
    if not v_admin and (select count(*) from thoughts where patron_id = v_patron and created_at > now() - interval '1 day') >= 5
      then raise exception 'You have started 5 conversations today. Please come back tomorrow.'; end if;
    insert into thoughts (patron_id, title, body, photos, photo_path, photo_alt, published_at)
    values (v_patron, v_title, v_body, v_photos, v_photos[1], v_alt, case when p_publish then now() end)
    returning id into v_id;
  else
    -- A published thought stays published, and keeps its date.
    update thoughts set title = v_title, body = v_body, photos = v_photos, photo_path = v_photos[1], photo_alt = v_alt,
      edited_at = case when published_at is not null then now() end,
      published_at = coalesce(published_at, case when p_publish then now() end)
    where id = p_id and removed_at is null and patron_id = v_patron
      and (published_at is null or v_body <> '')
    returning id into v_id;
    if v_id is null then raise exception 'You can only change what you wrote'; end if;
  end if;
  return v_id;
end $$;

-- Any patron can add a photo: at most 40 a day each, and only under the kind of name the website gives them.
create or replace function public.can_add_photo(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select my_patron_id() is not null and p_name ~ '^[0-9a-f-]{36}\.jpg$'
    and (select count(*) from storage.objects where bucket_id = 'thoughts' and owner_id = auth.uid()::text and created_at > now() - interval '1 day') < 40
$$;

revoke all on function public.save_thought(bigint, text, text, text, text, boolean, text[]), public.can_add_photo(text) from public, anon, authenticated;
grant execute on function public.save_thought(bigint, text, text, text, text, boolean, text[]), public.can_add_photo(text) to authenticated;

drop policy if exists "patrons add photos" on storage.objects;
create policy "patrons add photos" on storage.objects for insert to authenticated
with check (bucket_id = 'thoughts' and public.can_add_photo(name));

notify pgrst, 'reload schema';
