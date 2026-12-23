-- Deviate Society: patrons introduce themselves
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql.
--
-- Each patron can write one introduction. Only signed-in patrons can read them or see the photos.

create table if not exists public.introductions (
  id            bigint generated always as identity primary key,
  patron_id     bigint not null unique references public.patrons(id) on delete cascade,
  city          text not null,
  work          text not null,                       -- what they do
  why           text not null,                       -- why they joined
  photo_path    text,                                -- file name in the private "patrons" storage bucket
  created_at    timestamptz not null default now(),
  edited_at     timestamptz
);

-- An earlier version of this script also stored whether an introduction could be shown publicly. Introductions are for patrons only.
alter table public.introductions drop column if exists public_ok;
drop function if exists public.save_introduction(text, text, text, text, boolean);

-- Removing an introduction keeps the row, without its photo. "removed_at" says when, and "active" follows from it: true, or false once removed.
alter table public.introductions add column if not exists removed_at timestamptz;
alter table public.introductions add column if not exists active boolean generated always as (removed_at is null) stored;

-- Nobody touches the table directly. The website uses only the functions below.
alter table public.introductions enable row level security;
revoke all on public.introductions from anon, authenticated;

create or replace function public.is_patron() returns boolean
language sql stable security definer set search_path = public as $$
  select my_patron_id() is not null
$$;

-- ---------- Reading (patrons only; everyone else gets nothing) ----------
-- Admins come first, then the newest.
drop function if exists public.list_introductions(int, int); -- it now also returns the date
create or replace function public.list_introductions(p_limit int default 20, p_offset int default 0)
returns table (id bigint, name text, by_admin boolean, city text, work text, why text, photo_path text, created_at timestamptz, mine boolean)
language sql stable security definer set search_path = public as $$
  select i.id, shown_name(i.patron_id), p.is_admin, i.city, i.work, i.why, i.photo_path, i.created_at, i.patron_id = my_patron_id()
  from introductions i join patrons p on p.id = i.patron_id
  where is_patron() and i.active
  order by p.is_admin desc, i.created_at desc, i.id desc
  limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
$$;

-- Your own introduction, or nothing if you haven't written one.
create or replace function public.my_introduction() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', id, 'city', city, 'work', work, 'why', why, 'photo_path', photo_path)
  from introductions where patron_id = my_patron_id() and active
$$;

-- The latest comment someone else left on your thought, or under your comment, in the last 30 days.
create or replace function public.my_latest_reply()
returns table (id bigint, author text, thought_id bigint, thought text)
language sql stable security definer set search_path = public as $$
  select c.id, shown_name(c.patron_id), t.id, coalesce(t.title, left(t.body, 120))
  from thought_comments c
  join thoughts t on t.id = c.thought_id
  left join thought_comments parent on parent.id = c.parent_id
  where my_patron_id() in (t.patron_id, parent.patron_id) and c.patron_id <> my_patron_id()
    and c.removed_at is null and t.removed_at is null and t.published_at is not null
    and c.created_at > now() - interval '30 days'
  order by c.created_at desc, c.id desc limit 1
$$;

-- ---------- Writing ----------
create or replace function public.save_introduction(p_city text, p_work text, p_why text,
  p_photo_path text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_patron bigint := my_patron_id();
  v_city text := trim(coalesce(p_city, ''));
  v_work text := trim(coalesce(p_work, ''));
  v_why text := trim(coalesce(p_why, ''));
  v_photo text := nullif(p_photo_path, '');
begin
  if v_patron is null then raise exception 'Only patrons can introduce themselves'; end if;
  if v_city = '' then raise exception 'Please add your city'; end if;
  if v_work = '' then raise exception 'Please say what you do'; end if;
  if v_why = '' then raise exception 'Please say why you joined'; end if;
  if length(v_city) > 80 then raise exception 'Please keep your city under 80 characters'; end if;
  if length(v_work) > 120 then raise exception 'Please keep what you do under 120 characters'; end if;
  if length(v_why) > 5000 then raise exception 'Please keep why you joined under 5,000 characters'; end if;
  -- A photo has to be one this person uploaded.
  if v_photo is not null and split_part(v_photo, '/', 1) is distinct from auth.uid()::text
    then raise exception 'Please add the photo again'; end if;
  insert into introductions (patron_id, city, work, why, photo_path)
  values (v_patron, v_city, v_work, v_why, v_photo)
  on conflict (patron_id) do update set city = excluded.city, work = excluded.work, why = excluded.why,
    photo_path = excluded.photo_path, removed_at = null,
    -- Coming back after removing it counts as a new introduction, with a new date.
    created_at = case when introductions.active then introductions.created_at else now() end,
    edited_at = case when introductions.active then now() end;
end $$;

-- Patrons can remove their own. Admins can remove anyone's. The website deletes the photo itself.
create or replace function public.remove_introduction(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  update introductions set removed_at = now(), photo_path = null where id = p_id and active and (is_admin() or patron_id = my_patron_id());
  if not found then raise exception 'You can only remove what you wrote'; end if;
end $$;

-- ---------- Who may call what ----------
revoke all on function public.is_patron(), public.list_introductions(int, int), public.my_introduction(), public.my_latest_reply(),
  public.save_introduction(text, text, text, text), public.remove_introduction(bigint) from public, anon, authenticated;
grant execute on function public.is_patron(), public.list_introductions(int, int), public.my_introduction(), public.my_latest_reply(),
  public.save_introduction(text, text, text, text), public.remove_introduction(bigint) to authenticated;

-- ---------- Photos ----------
-- A private bucket: only signed-in patrons can open the photos. Each person's photos sit in a folder named after their login.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('patrons', 'patrons', false, 2097152, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "patrons see patron photos" on storage.objects;
create policy "patrons see patron photos" on storage.objects for select to authenticated
using (bucket_id = 'patrons' and public.is_patron());
drop policy if exists "patrons add own photo" on storage.objects;
create policy "patrons add own photo" on storage.objects for insert to authenticated
with check (bucket_id = 'patrons' and public.is_patron() and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "patrons delete own photo" on storage.objects;
create policy "patrons delete own photo" on storage.objects for delete to authenticated
using (bucket_id = 'patrons' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

notify pgrst, 'reload schema';
