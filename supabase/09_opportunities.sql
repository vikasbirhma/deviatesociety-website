-- Deviate Society: patrons offer to help (committees and other opportunities)
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql.
--
-- Each row is one patron interested in one opportunity. Every signed-in patron can see who offered to help with what, by first name.
-- Notes, full names and older offers are read in Supabase, in the view "offers_to_help". The website never gets them, and nothing here returns an email or a phone number.
-- The opportunities themselves are written in participate.html. "topic" is the short name used there, such as 'zine'.

create table if not exists public.interests (
  id          bigint generated always as identity primary key,
  patron_id   bigint not null references public.patrons(id) on delete cascade,
  topic       text not null,
  note        text,                                  -- what they would like to do, in their words
  created_at  timestamptz not null default now(),
  unique (patron_id, topic)
);

-- Taking an offer back keeps the row. "withdrawn_at" says when, and "active" follows from it: true, or false once taken back.
alter table public.interests add column if not exists withdrawn_at timestamptz;
alter table public.interests add column if not exists active boolean generated always as (withdrawn_at is null) stored;

-- True once the patron has offered through the form that says their first name is shown to other patrons.
-- Offers sent before that were promised "Other patrons won't see this", so they are not shown to other patrons.
alter table public.interests add column if not exists shared boolean not null default false;

-- Nobody touches the table directly. The website uses only the functions below.
alter table public.interests enable row level security;
revoke all on public.interests from anon, authenticated;

-- Earlier versions of these returned other things, one of them emails and phone numbers.
drop function if exists public.my_interests();
drop function if exists public.list_interests();
drop function if exists public.show_interest(text, text);

-- What you have offered so far.
create function public.my_interests()
returns table (topic text, note text, shared boolean)
language sql stable security definer set search_path = public as $$
  select i.topic, i.note, i.shared from interests i where i.patron_id = my_patron_id() and i.active
$$;

-- Who offered to help with what, by first name, for signed-in patrons. The same for admins.
-- "person" only tells two patrons with the same first name apart. It is not their id.
create function public.list_interests()
returns table (topic text, first_name text, person bigint)
language sql stable security definer set search_path = public as $$
  select i.topic, shown_name(i.patron_id), dense_rank() over (order by i.patron_id)
  from interests i
  where i.active and i.shared and my_patron_id() is not null
  order by i.created_at, i.id
$$;

-- For reading in Supabase: Table Editor > offers_to_help. The website cannot open it.
create or replace view public.offers_to_help with (security_invoker = true) as
  select i.topic, p.full_name, i.note, i.created_at as offered_on, i.active as still_offering, i.shared as shown_to_patrons
  from public.interests i join public.patrons p on p.id = i.patron_id
  order by i.created_at desc;
revoke all on public.offers_to_help from anon, authenticated;

-- Offer to help, change what you wrote, or offer again after taking it back.
-- "p_shared" says that the form told them other patrons will see their first name.
create or replace function public.show_interest(p_topic text, p_note text default null, p_shared boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_patron bigint := my_patron_id();
  v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if v_patron is null then raise exception 'Only patrons can offer to help'; end if;
  if p_topic is null or p_topic !~ '^[a-z-]{2,40}$' then raise exception 'Please choose what you would like to help with'; end if;
  if p_topic = 'other' and v_note is null then raise exception 'Please say what you could bring'; end if;
  if length(v_note) > 2000 then raise exception 'Please keep your note under 2,000 characters'; end if;
  if (select count(*) from interests where patron_id = v_patron and topic <> p_topic and active) >= 30
    then raise exception 'You have already offered a lot of help. Please write to Simeen instead'; end if;
  insert into interests (patron_id, topic, note, shared) values (v_patron, p_topic, v_note, coalesce(p_shared, false))
  on conflict (patron_id, topic) do update set note = excluded.note, shared = excluded.shared, withdrawn_at = null;
end $$;

-- Take your offer back. The row stays, marked inactive.
create or replace function public.withdraw_interest(p_topic text) returns void
language sql security definer set search_path = public as $$
  update interests set withdrawn_at = now() where topic = p_topic and patron_id = my_patron_id() and active
$$;

revoke all on function public.my_interests(), public.list_interests(), public.show_interest(text, text, boolean), public.withdraw_interest(text) from public, anon, authenticated;
grant execute on function public.my_interests(), public.list_interests(), public.show_interest(text, text, boolean), public.withdraw_interest(text) to authenticated;

notify pgrst, 'reload schema';
