-- Deviate Society: make the waitlist phone number optional
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- The website notices by itself and marks the WhatsApp number as optional.

alter table public.waitlist alter column phone drop not null;

create or replace function public.join_waitlist(p_name text, p_email text, p_phone text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(trim(p_name), '') = '' or length(p_name) > 120 then raise exception 'Please enter your name'; end if;
  if coalesce(trim(p_email), '') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'Please enter a valid email'; end if;
  if coalesce(trim(p_phone), '') <> ''
     and (length(regexp_replace(p_phone, '\D', '', 'g')) < 10 or length(p_phone) > 30) then raise exception 'Please enter a valid phone number'; end if;
  insert into public.waitlist (full_name, email, phone)
  values (trim(p_name), lower(trim(p_email)), nullif(trim(p_phone), ''))
  on conflict (email) do nothing;
end $$;
