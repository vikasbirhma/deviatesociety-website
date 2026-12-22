-- Deviate Society: patrons + commission payments
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.

create extension if not exists citext;

-- One row per PERSON
create table if not exists public.patrons (
  id         bigint generated always as identity primary key,  -- 1, 2, 3...
  full_name  text not null,
  phone      text,
  email      citext not null unique                            -- login; case-insensitive
);

-- One row per SPOT bought (a patron can buy more than one)
create table if not exists public.commission_payments (
  id               bigint generated always as identity primary key,
  patron_id        bigint not null references public.patrons(id),
  commission_name  text not null,                -- e.g. 'Daraz'
  payment_id       text not null unique,         -- Razorpay payment ID
  amount_inr       numeric(10,2) not null check (amount_inr >= 0),
  payment_date     timestamptz not null,         -- date + time, stored with time zone
  payer_name       text,                         -- name exactly as entered on this payment
  payer_phone      text                          -- phone exactly as entered on this payment
);

-- Existing tables from an earlier run get the new columns too
alter table public.commission_payments add column if not exists payer_name text;
alter table public.commission_payments add column if not exists payer_phone text;

create index if not exists commission_payments_patron_idx on public.commission_payments (patron_id);

-- Security: the website sees nothing, except a signed-in patron's OWN rows.
alter table public.patrons enable row level security;
alter table public.commission_payments enable row level security;

drop policy if exists "patron reads own row" on public.patrons;
create policy "patron reads own row" on public.patrons
for select to authenticated
using (email = (auth.jwt() ->> 'email'));

drop policy if exists "patron reads own payments" on public.commission_payments;
create policy "patron reads own payments" on public.commission_payments
for select to authenticated
using (patron_id in (select id from public.patrons where email = (auth.jwt() ->> 'email')));

-- No insert/update/delete policies: changes only via the Supabase dashboard.

-- Let signed-in patrons read (row-level security above limits them to their own rows).
-- Newer Supabase projects don't grant this automatically.
grant select on public.patrons, public.commission_payments to authenticated;
