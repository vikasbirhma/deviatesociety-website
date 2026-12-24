-- Deviate Society: the waitlist's weekly update as a simple on/off value
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 11_waitlist_art_forms.sql. If 03, 05, 10 or 11 is ever run again, run this again after it.
--
-- "updates_ok" replaces the date in "updates_ok_at": true = send the weekly update, false = don't.
-- It follows the person's latest choice, in the waitlist form or on the page the email's opt-out link opens
-- (weekly-updates.html?key=...). It has no effect on being on the waitlist.
-- Who gets the weekly update: select full_name, email, email_key from public.waitlist where updates_ok;

alter table public.waitlist add column if not exists updates_ok boolean not null default false;
alter table public.waitlist add column if not exists email_key uuid not null default gen_random_uuid(); -- the secret in their opt-out link
create unique index if not exists waitlist_email_key on public.waitlist (email_key);

-- Everyone who has already said yes stays on.
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'waitlist' and column_name = 'updates_ok_at') then
    update public.waitlist set updates_ok = true where updates_ok_at is not null;
    alter table public.waitlist drop column updates_ok_at;
  end if;
end $$;

drop function if exists public.join_waitlist(text, text, text);
drop function if exists public.join_waitlist(text, text, text, boolean);
create or replace function public.join_waitlist(p_name text, p_email text, p_phone text, p_updates boolean default false,
  p_art_forms text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(trim(p_name), '') = '' or length(p_name) > 120 then raise exception 'Please enter your name'; end if;
  if coalesce(trim(p_email), '') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'Please enter a valid email'; end if;
  if coalesce(trim(p_phone), '') <> ''
     and (length(regexp_replace(p_phone, '\D', '', 'g')) < 10 or length(p_phone) > 30) then raise exception 'Please enter a valid phone number'; end if;
  if length(p_art_forms) > 500 then raise exception 'Please keep the art forms under 500 characters'; end if;
  insert into public.waitlist as w (full_name, email, phone, updates_ok, art_forms)
  values (trim(p_name), lower(trim(p_email)), nullif(trim(p_phone), ''), coalesce(p_updates, false), nullif(trim(p_art_forms), ''))
  -- Someone already on the list who fills in the form again: the weekly update follows the box as they left it this time,
  -- and art forms are added if they gave none before. Nothing else about them changes.
  on conflict (email) do update set updates_ok = excluded.updates_ok, art_forms = coalesce(w.art_forms, excluded.art_forms);
end $$;
revoke all on function public.join_waitlist(text, text, text, boolean, text) from public;
grant execute on function public.join_waitlist(text, text, text, boolean, text) to anon, authenticated;

-- The opt-out page. The key in the link is the only thing needed, so people don't have to log in.
create or replace function public.set_waitlist_updates(p_key uuid, p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if p_on is null then return false; end if;
  update waitlist set updates_ok = p_on where email_key = p_key;
  return found;
end $$;
revoke all on function public.set_waitlist_updates(uuid, boolean) from public;
grant execute on function public.set_waitlist_updates(uuid, boolean) to anon, authenticated;

notify pgrst, 'reload schema';
