-- Deviate Society: more about each patron in their introduction, and permission for weekly updates on the waitlist
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Run it BEFORE the final proofread goes live. The pages that are live now keep working with it.
-- Needs 03_waitlist.sql and 08_introductions.sql. If 03, 05 or 08 is ever run again, run this again after it.
--
-- ---------- Introductions ----------
-- Adds four optional answers: a fun fact, a favourite art form, and Instagram and LinkedIn names.

alter table public.introductions add column if not exists fun_fact text;
alter table public.introductions add column if not exists art_form text;
alter table public.introductions add column if not exists instagram text;   -- only the name, without @ or the address
alter table public.introductions add column if not exists linkedin text;    -- only the part after linkedin.com/in/

drop function if exists public.list_introductions(int, int); -- it now also returns the new answers
create function public.list_introductions(p_limit int default 20, p_offset int default 0)
returns table (id bigint, name text, by_admin boolean, city text, work text, why text, photo_path text, created_at timestamptz, mine boolean,
  fun_fact text, art_form text, instagram text, linkedin text)
language sql stable security definer set search_path = public as $$
  select i.id, shown_name(i.patron_id), p.is_admin, i.city, i.work, i.why, i.photo_path, i.created_at, i.patron_id = my_patron_id(),
    i.fun_fact, i.art_form, i.instagram, i.linkedin
  from introductions i join patrons p on p.id = i.patron_id
  where is_patron() and i.active
  order by p.is_admin desc, i.created_at desc, i.id desc
  limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
$$;

create or replace function public.my_introduction() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', id, 'city', city, 'work', work, 'why', why, 'photo_path', photo_path,
    'fun_fact', fun_fact, 'art_form', art_form, 'instagram', instagram, 'linkedin', linkedin)
  from introductions where patron_id = my_patron_id() and active
$$;

drop function if exists public.save_introduction(text, text, text, text);
create or replace function public.save_introduction(p_city text, p_work text, p_why text, p_photo_path text default null,
  p_fun_fact text default null, p_art_form text default null, p_instagram text default null, p_linkedin text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_patron bigint := my_patron_id();
  v_city text := trim(coalesce(p_city, ''));
  v_work text := trim(coalesce(p_work, ''));
  v_why text := trim(coalesce(p_why, ''));
  v_photo text := nullif(p_photo_path, '');
  v_fact text := nullif(trim(p_fun_fact), '');
  v_art text := nullif(trim(p_art_form), '');
  v_insta text := nullif(trim(p_instagram), '');
  v_linkedin text := nullif(trim(p_linkedin), '');
begin
  if v_patron is null then raise exception 'Only patrons can introduce themselves'; end if;
  if v_city = '' then raise exception 'Please add your city'; end if;
  if v_work = '' then raise exception 'Please say what you do'; end if;
  if v_why = '' then raise exception 'Please say why you joined'; end if;
  if length(v_city) > 80 then raise exception 'Please keep your city under 80 characters'; end if;
  if length(v_work) > 120 then raise exception 'Please keep what you do under 120 characters'; end if;
  if length(v_why) > 5000 then raise exception 'Please keep why you joined under 5,000 characters'; end if;
  if length(v_fact) > 300 then raise exception 'Please keep your fun fact under 300 characters'; end if;
  if length(v_art) > 120 then raise exception 'Please keep your favourite art form under 120 characters'; end if;
  if v_insta !~ '^[A-Za-z0-9_.]{1,30}$' then raise exception 'Please check your Instagram name'; end if;
  if length(v_linkedin) > 200 or v_linkedin ~ '[\s/?#<>"]' then raise exception 'Please paste the link to your LinkedIn profile'; end if;
  -- A photo has to be one this person uploaded.
  if v_photo is not null and split_part(v_photo, '/', 1) is distinct from auth.uid()::text
    then raise exception 'Please add the photo again'; end if;
  insert into introductions (patron_id, city, work, why, photo_path, fun_fact, art_form, instagram, linkedin)
  values (v_patron, v_city, v_work, v_why, v_photo, v_fact, v_art, v_insta, v_linkedin)
  on conflict (patron_id) do update set city = excluded.city, work = excluded.work, why = excluded.why, photo_path = excluded.photo_path,
    fun_fact = excluded.fun_fact, art_form = excluded.art_form, instagram = excluded.instagram, linkedin = excluded.linkedin, removed_at = null,
    -- Coming back after removing it counts as a new introduction, with a new date.
    created_at = case when introductions.active then introductions.created_at else now() end,
    edited_at = case when introductions.active then now() end;
end $$;

revoke all on function public.list_introductions(int, int), public.my_introduction(),
  public.save_introduction(text, text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.list_introductions(int, int), public.my_introduction(),
  public.save_introduction(text, text, text, text, text, text, text, text) to authenticated;

-- ---------- Waitlist ----------
-- "updates_ok_at" is when the person ticked the box for the weekly update. Empty means they did not ask for it: don't send it to them.
-- The WhatsApp number is optional here too, as in 05_phone_optional.sql.
alter table public.waitlist add column if not exists updates_ok_at timestamptz;
alter table public.waitlist alter column phone drop not null;

drop function if exists public.join_waitlist(text, text, text);
create or replace function public.join_waitlist(p_name text, p_email text, p_phone text, p_updates boolean default false)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(trim(p_name), '') = '' or length(p_name) > 120 then raise exception 'Please enter your name'; end if;
  if coalesce(trim(p_email), '') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'Please enter a valid email'; end if;
  if coalesce(trim(p_phone), '') <> ''
     and (length(regexp_replace(p_phone, '\D', '', 'g')) < 10 or length(p_phone) > 30) then raise exception 'Please enter a valid phone number'; end if;
  insert into public.waitlist as w (full_name, email, phone, updates_ok_at)
  values (trim(p_name), lower(trim(p_email)), nullif(trim(p_phone), ''), case when p_updates then now() end)
  -- Someone already on the list who ticks the box later is asking for the updates too. Nothing else about them changes.
  on conflict (email) do update set updates_ok_at = coalesce(w.updates_ok_at, excluded.updates_ok_at);
end $$;
revoke all on function public.join_waitlist(text, text, text, boolean) from public;
grant execute on function public.join_waitlist(text, text, text, boolean) to anon, authenticated;

notify pgrst, 'reload schema';
