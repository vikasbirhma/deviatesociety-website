-- Deviate Society: patrons table
-- Run once in Supabase: SQL Editor > New query > paste > Run.
-- Columns match the Razorpay export so it can be imported as CSV.

create extension if not exists citext;

drop table if exists public.patrons;

create table public.patrons (
  id               uuid primary key default gen_random_uuid(),
  payment_date     timestamptz not null,
  commission_name  text not null default 'Daraz',
  amount_inr       numeric(10,2) not null check (amount_inr >= 0),
  payment_id       text not null unique,   -- Razorpay payment ID, e.g. pay_XXXXXXXX
  full_name        text not null,
  phone            text,
  email            citext not null,        -- used for login; case-insensitive
  created_at       timestamptz not null default now()
);

create index if not exists patrons_email_idx on public.patrons (email);

-- Security: the website can't read or change this table,
-- except a signed-in patron reading their OWN rows (matched by login email).
alter table public.patrons enable row level security;

create policy "patron reads own rows" on public.patrons
for select to authenticated
using (email = (auth.jwt() ->> 'email'));

-- No insert/update/delete policies: rows are added and edited only
-- in the Supabase dashboard (Table editor or CSV import).
