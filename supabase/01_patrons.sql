-- Deviate Society: patrons table
-- Run once in Supabase: SQL Editor > New query > paste > Run.
-- Columns match the Razorpay export so it can be imported as CSV.

create extension if not exists citext;

create table if not exists public.patrons (
  id               bigint generated always as identity primary key,  -- 1, 2, 3... in the order rows are added
  payment_date     timestamptz not null,   -- date and time of payment, stored with time zone (IST = +05:30)
  commission_name  text not null,
  amount_inr       numeric(10,2) not null check (amount_inr >= 0),
  payment_id       text not null unique,   -- Razorpay payment ID, e.g. pay_XXXXXXXX
  full_name        text not null,
  phone            text,
  email            citext not null         -- used for login; case-insensitive
);

create index if not exists patrons_email_idx on public.patrons (email);

-- Security: the website can't read or change this table,
-- except a signed-in patron reading their OWN rows (matched by login email).
alter table public.patrons enable row level security;

drop policy if exists "patron reads own rows" on public.patrons;
create policy "patron reads own rows" on public.patrons
for select to authenticated
using (email = (auth.jwt() ->> 'email'));

-- No insert/update/delete policies: rows are added and edited only
-- in the Supabase dashboard (Table editor or CSV import).
