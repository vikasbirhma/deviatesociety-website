-- Deviate Society: an on/off value for our weekly emails, in "patrons" and in "waitlist"
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run: it never changes a choice someone has made.
-- Needs 11_waitlist_art_forms.sql. If 03, 05, 10 or 11 is ever run again, run this again after it.
--
-- weekly_emails = true: send the weekly email. false: they opted out, or never said yes.
-- It has no effect on login codes, on being on the waitlist, or on the email that a new commission has opened.
-- Who gets them: select email, email_key from public.patrons where weekly_emails;
--                select email, email_key from public.waitlist where weekly_emails;

-- email_key is the secret in a person's opt-out link: weekly-updates.html?key=...
alter table public.patrons  add column if not exists weekly_emails boolean not null default true;   -- patrons get them unless they opt out
alter table public.patrons  add column if not exists email_key uuid not null default gen_random_uuid();
alter table public.waitlist add column if not exists weekly_emails boolean not null default false;  -- as they leave the box in the form
alter table public.waitlist add column if not exists email_key uuid not null default gen_random_uuid();
create unique index if not exists patrons_email_key on public.patrons (email_key);
create unique index if not exists waitlist_email_key on public.waitlist (email_key);

-- Everyone on the waitlist who has already said yes stays on. The date it was kept in goes away.
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'waitlist' and column_name = 'updates_ok_at') then
    update public.waitlist set weekly_emails = true where updates_ok_at is not null;
    alter table public.waitlist drop column updates_ok_at;
  end if;
end $$;

-- The waitlist form.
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
  insert into public.waitlist as w (full_name, email, phone, weekly_emails, art_forms)
  values (trim(p_name), lower(trim(p_email)), nullif(trim(p_phone), ''), coalesce(p_updates, false), nullif(trim(p_art_forms), ''))
  -- Someone already on the list who fills in the form again: the weekly email follows the box as they left it this time,
  -- and art forms are added if they gave none before. Nothing else about them changes, and nothing in "patrons" does.
  on conflict (email) do update set weekly_emails = excluded.weekly_emails, art_forms = coalesce(w.art_forms, excluded.art_forms);
end $$;
revoke all on function public.join_waitlist(text, text, text, boolean, text) from public;
grant execute on function public.join_waitlist(text, text, text, boolean, text) to anon, authenticated;

-- The opt-out page. The key in the link is the only thing needed, so people don't have to log in.
-- Someone who is both a patron and on the waitlist only has to do it once: it changes both.
create or replace function public.set_weekly_emails(p_key uuid, p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_email citext;
begin
  if p_on is null then return false; end if;
  select email into v_email from (select email from patrons where email_key = p_key union all select email from waitlist where email_key = p_key) x limit 1;
  if v_email is null then return false; end if;
  update patrons set weekly_emails = p_on where email = v_email;
  update waitlist set weekly_emails = p_on where email = v_email;
  return true;
end $$;
revoke all on function public.set_weekly_emails(uuid, boolean) from public;
grant execute on function public.set_weekly_emails(uuid, boolean) to anon, authenticated;

notify pgrst, 'reload schema';
