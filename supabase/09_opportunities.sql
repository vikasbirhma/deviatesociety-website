-- Deviate Society: patrons offer to help (committees and other opportunities)
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql.
--
-- Each row is one patron interested in one opportunity. Patrons see only their own. Admins see everyone's, with contact details.
-- The opportunities themselves are written in opportunities.html. "topic" is the short name used there, such as 'zine'.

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

-- Nobody touches the table directly. The website uses only the functions below.
alter table public.interests enable row level security;
revoke all on public.interests from anon, authenticated;

-- What you have offered so far.
create or replace function public.my_interests()
returns table (topic text, note text)
language sql stable security definer set search_path = public as $$
  select i.topic, i.note from interests i where i.patron_id = my_patron_id() and i.active
$$;

-- Everyone whose offer still stands, for admins only.
create or replace function public.list_interests()
returns table (topic text, name text, email text, phone text, note text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select i.topic, p.full_name, p.email::text, p.phone, i.note, i.created_at
  from interests i join patrons p on p.id = i.patron_id
  where is_admin() and i.active
  order by i.created_at desc, i.id desc
$$;

-- Offer to help, change what you wrote, or offer again after taking it back.
create or replace function public.show_interest(p_topic text, p_note text default null) returns void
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
  insert into interests (patron_id, topic, note) values (v_patron, p_topic, v_note)
  on conflict (patron_id, topic) do update set note = excluded.note, withdrawn_at = null;
end $$;

-- Take your offer back. The row stays, marked inactive.
create or replace function public.withdraw_interest(p_topic text) returns void
language sql security definer set search_path = public as $$
  update interests set withdrawn_at = now() where topic = p_topic and patron_id = my_patron_id() and active
$$;

revoke all on function public.my_interests(), public.list_interests(), public.show_interest(text, text), public.withdraw_interest(text) from public, anon, authenticated;
grant execute on function public.my_interests(), public.list_interests(), public.show_interest(text, text), public.withdraw_interest(text) to authenticated;

notify pgrst, 'reload schema';
