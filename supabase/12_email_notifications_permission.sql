-- Deviate Society: one table that says who may get our weekly emails, for patrons and the waitlist alike
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run: it never changes a choice someone has made.
-- Needs 11_waitlist_art_forms.sql. If 03, 05, 10 or 11 is ever run again, run this again after it.
--
-- Each email is in the table once, even if the person is both a patron and on the waitlist.
-- allowed = true: send the weekly emails. allowed = false: don't.
-- It has no effect on login codes, on being on the waitlist, or on the email that a new commission has opened.
-- Who gets the weekly emails: select email, link_key from public.email_notifications_permission where allowed;

create table if not exists public.email_notifications_permission (
  email     citext primary key,
  allowed   boolean not null,
  link_key  uuid not null unique default gen_random_uuid()   -- the secret in their opt-out link: weekly-updates.html?key=...
);
-- Locked down: nobody can read or write the table from the website.
alter table public.email_notifications_permission enable row level security;
revoke all on public.email_notifications_permission from anon, authenticated;

-- Everyone we have today. Patrons start as allowed. People on the waitlist start as they left the box:
-- those who joined before the box existed were never asked, so they start as not allowed.
insert into public.email_notifications_permission (email, allowed)
  select email, true from public.patrons on conflict (email) do nothing;
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'waitlist' and column_name = 'updates_ok_at') then
    insert into public.email_notifications_permission (email, allowed)
      select email, updates_ok_at is not null from public.waitlist on conflict (email) do nothing;
    alter table public.waitlist drop column updates_ok_at;   -- the new table replaces it
  end if;
end $$;

-- Anyone added later gets a row too, also when they are imported.
create or replace function public.add_email_permission() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into email_notifications_permission (email, allowed) values (new.email, tg_table_name = 'patrons') on conflict (email) do nothing;
  return new;
end $$;
revoke all on function public.add_email_permission() from public, anon, authenticated;
drop trigger if exists add_email_permission on public.patrons;
create trigger add_email_permission after insert or update of email on public.patrons for each row execute function public.add_email_permission();
drop trigger if exists add_email_permission on public.waitlist;
create trigger add_email_permission after insert or update of email on public.waitlist for each row execute function public.add_email_permission();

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
  insert into public.waitlist as w (full_name, email, phone, art_forms)
  values (trim(p_name), lower(trim(p_email)), nullif(trim(p_phone), ''), nullif(trim(p_art_forms), ''))
  -- Someone already on the list who fills in the form again: art forms are added if they gave none before. Nothing else changes.
  on conflict (email) do update set art_forms = coalesce(w.art_forms, excluded.art_forms);
  -- The latest choice counts, also for someone who is a patron or filled in the form before.
  insert into email_notifications_permission as e (email, allowed) values (lower(trim(p_email)), coalesce(p_updates, false))
  on conflict (email) do update set allowed = excluded.allowed;
end $$;
revoke all on function public.join_waitlist(text, text, text, boolean, text) from public;
grant execute on function public.join_waitlist(text, text, text, boolean, text) to anon, authenticated;

-- The opt-out page. The key in the link is the only thing needed, so people don't have to log in.
create or replace function public.set_email_permission(p_key uuid, p_allowed boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if p_allowed is null then return false; end if;
  update email_notifications_permission set allowed = p_allowed where link_key = p_key;
  return found;
end $$;
revoke all on function public.set_email_permission(uuid, boolean) from public;
grant execute on function public.set_email_permission(uuid, boolean) to anon, authenticated;

notify pgrst, 'reload schema';
