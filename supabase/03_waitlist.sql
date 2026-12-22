-- Deviate Society: waitlist for the next commission
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.

create extension if not exists citext;

-- If you already ran the earlier version, make phone required:
-- alter table public.waitlist alter column phone set not null;

create table if not exists public.waitlist (
  id          bigint generated always as identity primary key,
  joined_at   timestamptz not null default now(),
  full_name   text not null,
  email       citext not null unique,
  phone       text not null,
  source      text not null default 'website'   -- 'website' or 'tally' (imported)
);

-- Locked down: nobody can read or write the table directly from the website.
alter table public.waitlist enable row level security;
revoke all on public.waitlist from anon, authenticated;

-- The website joins through this function only. It never says whether an
-- email was already on the list, so nobody can use it to look people up.
drop function if exists public.join_waitlist(text, text, text);
create function public.join_waitlist(p_name text, p_email text, p_phone text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(trim(p_name), '') = '' or length(p_name) > 120 then raise exception 'Please enter your name'; end if;
  if trim(p_email) !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'Please enter a valid email'; end if;
  if length(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')) < 10 or length(p_phone) > 30 then raise exception 'Please enter your phone number'; end if;
  insert into public.waitlist (full_name, email, phone)
  values (trim(p_name), lower(trim(p_email)), trim(p_phone))
  on conflict (email) do nothing;
end $$;

-- The homepage counter: returns only the number, never names or emails.
create or replace function public.waitlist_count()
returns bigint
language sql stable security definer set search_path = public as $$
  select count(*) from public.waitlist
$$;

revoke all on function public.join_waitlist(text, text, text) from public;
revoke all on function public.waitlist_count() from public;
grant execute on function public.join_waitlist(text, text, text) to anon, authenticated;
grant execute on function public.waitlist_count() to anon, authenticated;
