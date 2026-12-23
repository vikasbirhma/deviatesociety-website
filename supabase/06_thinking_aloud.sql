-- Deviate Society: "Thinking aloud" (thoughts, conversations and comments)
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 01_schema.sql, and Simeen's own row in patrons.
--
-- Everyone can read. Patrons can comment, reply and start conversations.
-- Admins can also keep drafts, add photos, pin, and remove what others wrote.
-- Everyone writes under their own first name. Today Simeen is the only admin.

create extension if not exists citext;

-- Two new columns on patrons.
alter table public.patrons add column if not exists is_admin boolean not null default false;
alter table public.patrons add column if not exists public_name text;  -- the first name they chose to show; empty until they confirm it

-- Simeen is the admin. To add another admin later, set is_admin to true on their row.
do $$ begin
  update public.patrons set is_admin = true, public_name = coalesce(public_name, 'Simeen') where email = 'simeenkaleem@gmail.com';
  if not found then raise exception 'No patron has the email simeenkaleem@gmail.com, so nobody was marked as admin'; end if;
end $$;

-- Patrons can read their own row but never change it, so nobody can make themselves admin.
revoke insert, update, delete, truncate on public.patrons from anon, authenticated;

create table if not exists public.thoughts (
  id            bigint generated always as identity primary key,
  patron_id     bigint not null references public.patrons(id),  -- who wrote it
  title         text,
  body          text not null default '',
  photo_path    text,                                   -- file name in the "thoughts" storage bucket
  photo_alt     text,                                   -- what the photo shows, for people who can't see it
  pinned        boolean not null default false,
  created_at    timestamptz not null default now(),
  published_at  timestamptz,                            -- empty = draft
  edited_at     timestamptz,
  removed_at    timestamptz                             -- hidden, but kept in case it was a mistake
);

create table if not exists public.thought_comments (
  id            bigint generated always as identity primary key,
  thought_id    bigint not null references public.thoughts(id) on delete cascade,
  parent_id     bigint references public.thought_comments(id) on delete cascade,
  patron_id     bigint not null references public.patrons(id),  -- who wrote it
  body          text not null,
  created_at    timestamptz not null default now(),
  edited_at     timestamptz,
  removed_at    timestamptz
);
create index if not exists thought_comments_thought_idx on public.thought_comments (thought_id, created_at);
create index if not exists thought_comments_patron_idx on public.thought_comments (patron_id, created_at);

-- An earlier version of this script left patron_id empty for Simeen. Fill it in, if that version was run.
update public.thoughts set patron_id = (select id from public.patrons where email = 'simeenkaleem@gmail.com') where patron_id is null;
update public.thought_comments set patron_id = (select id from public.patrons where email = 'simeenkaleem@gmail.com') where patron_id is null;
alter table public.thoughts alter column patron_id set not null;
alter table public.thought_comments alter column patron_id set not null;

-- Nobody touches the tables directly. The website uses only the functions below,
-- so emails, full names and drafts can never leak out.
alter table public.thoughts enable row level security;
alter table public.thought_comments enable row level security;
revoke all on public.thoughts, public.thought_comments from anon, authenticated;

-- ---------- Who is signed in ----------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from patrons where email = (auth.jwt() ->> 'email')::citext and is_admin)
$$;

create or replace function public.my_patron_id() returns bigint
language sql stable security definer set search_path = public as $$
  select id from patrons where email = (auth.jwt() ->> 'email')::citext
$$;

create or replace function public.shown_name(p_patron bigint) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(public_name, initcap(split_part(trim(full_name), ' ', 1))) from patrons where id = p_patron
$$;

-- { role: 'admin' | 'patron' | null, name, named }  named = they have confirmed their name
create or replace function public.thinking_me() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('role', case when is_admin then 'admin' else 'patron' end,
       'name', shown_name(id), 'named', public_name is not null) from patrons where id = my_patron_id()),
    jsonb_build_object('role', null))
$$;

create or replace function public.set_public_name(p_name text) returns text
language plpgsql security definer set search_path = public as $$
declare v text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if my_patron_id() is null then raise exception 'Only patrons can do this'; end if;
  if v = '' or length(v) > 40 then raise exception 'Please enter your first name'; end if;
  -- Nobody can take an admin's name, unless it is their own name too.
  if exists (select 1 from patrons a, patrons me where a.is_admin and me.id = my_patron_id() and a.id <> me.id
      and lower(shown_name(a.id)) = any (regexp_split_to_array(lower(v), '\W+'))
      and lower(shown_name(a.id)) <> all (regexp_split_to_array(lower(me.full_name), '\W+')))
    then raise exception 'Please use your own first name'; end if;
  update patrons set public_name = v where id = my_patron_id();
  return v;
end $$;

-- ---------- Reading (everyone) ----------
drop function if exists public.list_thoughts(int, int);
create function public.list_thoughts(p_limit int default 20, p_offset int default 0)
returns table (id bigint, title text, excerpt text, author text, by_admin boolean, pinned boolean,
               published_at timestamptz, minutes int, comments bigint)
language sql stable security definer set search_path = public as $$
  select t.id, t.title, left(t.body, 280), shown_name(t.patron_id), p.is_admin, t.pinned, t.published_at,
    ceil(coalesce(array_length(regexp_split_to_array(trim(t.body), '\s+'), 1), 0) / 220.0)::int,
    (select count(*) from thought_comments c where c.thought_id = t.id and c.removed_at is null)
  from thoughts t join patrons p on p.id = t.patron_id
  where t.published_at is not null and t.removed_at is null
  order by t.pinned desc, t.published_at desc, t.id desc
  limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
$$;

-- One thought with its comments. A draft is returned only to the admin who wrote it.
create or replace function public.get_thought(p_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', t.id, 'title', t.title, 'body', t.body, 'photo_path', t.photo_path, 'photo_alt', t.photo_alt,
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

-- ---------- Writing ----------
-- Start something new, or edit your own. Only admins can keep drafts and add photos; what a patron writes is live at once.
create or replace function public.save_thought(p_id bigint, p_title text, p_body text,
  p_photo_path text default null, p_photo_alt text default null, p_publish boolean default true) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_admin boolean := is_admin();
  v_patron bigint := my_patron_id();
  v_title text := nullif(trim(coalesce(p_title, '')), '');
  v_body text := trim(coalesce(p_body, ''));
  v_id bigint;
begin
  if v_patron is null then raise exception 'Only patrons can start a conversation'; end if;
  if length(v_title) > 200 then raise exception 'Please keep the title under 200 characters'; end if;
  if length(v_body) > 100000 then raise exception 'This is too long to save'; end if;
  if v_body = '' and (p_publish or not v_admin) then raise exception 'Please write something first'; end if;
  if not v_admin then p_photo_path := null; p_photo_alt := null; p_publish := true; end if;

  if p_id is null then
    if not v_admin and (select count(*) from thoughts where patron_id = v_patron and created_at > now() - interval '1 day') >= 5
      then raise exception 'You have started 5 conversations today. Please come back tomorrow.'; end if;
    insert into thoughts (patron_id, title, body, photo_path, photo_alt, published_at)
    values (v_patron, v_title, v_body, p_photo_path, nullif(trim(coalesce(p_photo_alt, '')), ''), case when p_publish then now() end)
    returning id into v_id;
  else
    -- A published thought stays published, and keeps its date.
    update thoughts set title = v_title, body = v_body, photo_path = p_photo_path,
      photo_alt = nullif(trim(coalesce(p_photo_alt, '')), ''),
      edited_at = case when published_at is not null then now() end,
      published_at = coalesce(published_at, case when p_publish then now() end)
    where id = p_id and removed_at is null and patron_id = v_patron
      and (published_at is null or v_body <> '')
    returning id into v_id;
    if v_id is null then raise exception 'You can only change what you wrote'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.my_drafts()
returns table (id bigint, title text, excerpt text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select id, title, left(body, 280), created_at from thoughts
  where patron_id = my_patron_id() and published_at is null and removed_at is null order by created_at desc
$$;

create or replace function public.pin_thought(p_id bigint, p_pinned boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Only an admin can do this'; end if;
  update thoughts set pinned = coalesce(p_pinned, false) where id = p_id;
end $$;

create or replace function public.remove_thought(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  update thoughts set removed_at = now()
  where id = p_id and removed_at is null and (is_admin() or patron_id = my_patron_id());
  if not found then raise exception 'You can only remove what you wrote'; end if;
end $$;

create or replace function public.add_comment(p_thought bigint, p_body text, p_parent bigint default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_patron bigint := my_patron_id();
  v_body text := trim(coalesce(p_body, ''));
  v_parent bigint;
  v_id bigint;
begin
  if v_patron is null then raise exception 'Only patrons can comment'; end if;
  if v_body = '' then raise exception 'Please write something first'; end if;
  if length(v_body) > 20000 then raise exception 'Please keep comments under 20,000 characters'; end if;
  if not exists (select 1 from thoughts where id = p_thought and published_at is not null and removed_at is null)
    then raise exception 'This thought is no longer here'; end if;
  if not is_admin() and (select count(*) from thought_comments where patron_id = v_patron and created_at > now() - interval '1 hour') >= 30
    then raise exception 'That is a lot of comments in an hour. Please try again a little later.'; end if;
  if p_parent is not null then
    -- A reply to a reply sits under the same first comment.
    select coalesce(parent_id, id) into v_parent from thought_comments
      where id = p_parent and thought_id = p_thought and removed_at is null;
    if v_parent is null then raise exception 'That comment is no longer here'; end if;
  end if;
  insert into thought_comments (thought_id, parent_id, patron_id, body) values (p_thought, v_parent, v_patron, v_body) returning id into v_id;
  return v_id;
end $$;

create or replace function public.edit_comment(p_id bigint, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare v_body text := trim(coalesce(p_body, ''));
begin
  if v_body = '' then raise exception 'Please write something first'; end if;
  if length(v_body) > 20000 then raise exception 'Please keep comments under 20,000 characters'; end if;
  update thought_comments set body = v_body, edited_at = now()
  where id = p_id and removed_at is null
    and patron_id = my_patron_id();
  if not found then raise exception 'You can only change what you wrote'; end if;
end $$;

create or replace function public.remove_comment(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  update thought_comments set removed_at = now()
  where id = p_id and removed_at is null and (is_admin() or patron_id = my_patron_id());
  if not found then raise exception 'You can only remove what you wrote'; end if;
end $$;

-- ---------- Who may call what ----------
revoke all on function public.is_admin(), public.my_patron_id(), public.shown_name(bigint), public.thinking_me(),
  public.set_public_name(text), public.list_thoughts(int, int), public.get_thought(bigint),
  public.save_thought(bigint, text, text, text, text, boolean), public.my_drafts(), public.pin_thought(bigint, boolean),
  public.remove_thought(bigint), public.add_comment(bigint, text, bigint), public.edit_comment(bigint, text),
  public.remove_comment(bigint) from public, anon, authenticated;
grant execute on function public.list_thoughts(int, int), public.get_thought(bigint) to anon, authenticated;
grant execute on function public.is_admin(), public.thinking_me(), public.set_public_name(text),
  public.save_thought(bigint, text, text, text, text, boolean), public.my_drafts(), public.pin_thought(bigint, boolean),
  public.remove_thought(bigint), public.add_comment(bigint, text, bigint), public.edit_comment(bigint, text),
  public.remove_comment(bigint) to authenticated;

-- ---------- Photos ----------
-- Anyone can see them; only admins can add or delete them. Up to 8 MB each.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('thoughts', 'thoughts', true, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "admins add photos" on storage.objects;
create policy "admins add photos" on storage.objects for insert to authenticated
with check (bucket_id = 'thoughts' and public.is_admin());
drop policy if exists "admins delete photos" on storage.objects;
create policy "admins delete photos" on storage.objects for delete to authenticated
using (bucket_id = 'thoughts' and public.is_admin());
drop policy if exists "admins list photos" on storage.objects;
create policy "admins list photos" on storage.objects for select to authenticated
using (bucket_id = 'thoughts' and public.is_admin());

-- Clean up what the earlier version of this script called "simeen".
drop policy if exists "simeen adds photos" on storage.objects;
drop policy if exists "simeen deletes photos" on storage.objects;
drop policy if exists "simeen lists photos" on storage.objects;
drop function if exists public.is_simeen();

notify pgrst, 'reload schema';
