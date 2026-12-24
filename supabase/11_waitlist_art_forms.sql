-- Deviate Society: the art forms people on the waitlist would like to patronage
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 10_final_proofread.sql. If 03, 05 or 10 is ever run again, run this again after it.
-- The website notices by itself: the "art forms" question shows up in the waitlist form once this has been run.
-- To read the answers: select full_name, email, art_forms from public.waitlist where art_forms is not null;

alter table public.waitlist add column if not exists art_forms text;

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
  insert into public.waitlist as w (full_name, email, phone, updates_ok_at, art_forms)
  values (trim(p_name), lower(trim(p_email)), nullif(trim(p_phone), ''), case when p_updates then now() end, nullif(trim(p_art_forms), ''))
  -- Someone already on the list can still ask for the updates, or add their art forms if they gave none before. Nothing else about them changes.
  on conflict (email) do update set updates_ok_at = coalesce(w.updates_ok_at, excluded.updates_ok_at),
    art_forms = coalesce(w.art_forms, excluded.art_forms);
end $$;
revoke all on function public.join_waitlist(text, text, text, boolean, text) from public;
grant execute on function public.join_waitlist(text, text, text, boolean, text) to anon, authenticated;

notify pgrst, 'reload schema';
