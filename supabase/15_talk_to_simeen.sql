-- Deviate Society: Simeen's Sunday call and one-to-one bookings
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql.
--
-- The code of the website is public, so the Google Meet and Calendly links are kept here. Only a logged-in patron can get them.
-- To add or change a link: Table Editor > talk_links. A box shows on the website only while its row has a link and "active" is on.

create table if not exists public.talk_links (
  kind    text primary key check (kind in ('sunday', 'one-to-one')),
  url     text check (url ~ '^https://'),
  active  boolean not null default true
);
insert into public.talk_links (kind) values ('sunday'), ('one-to-one') on conflict do nothing;

-- Nobody touches the table directly. The website uses only the function below.
alter table public.talk_links enable row level security;
revoke all on public.talk_links from anon, authenticated;

create or replace function public.list_talk_links()
returns table (kind text, url text)
language sql stable security definer set search_path = public as $$
  select t.kind, t.url from talk_links t where t.active and t.url is not null and my_patron_id() is not null
$$;
revoke all on function public.list_talk_links() from public, anon, authenticated;
grant execute on function public.list_talk_links() to authenticated;

notify pgrst, 'reload schema';
