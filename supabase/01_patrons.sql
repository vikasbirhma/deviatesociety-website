-- Deviate Society: patrons table (step 1)
-- Run this once in Supabase: SQL Editor > New query > paste > Run.
-- Money is stored in paise (Rs 4,000 = 400000), the unit Razorpay uses.

create extension if not exists citext;

create table if not exists public.patrons (
  id                  uuid primary key default gen_random_uuid(),
  name                text not null,
  email               citext not null unique,          -- used for login; case-insensitive
  phone               text,
  city                text,
  country             text default 'India',
  commission          text not null default 'daraz',   -- which commission they joined
  razorpay_payment_id text unique,                     -- from the Razorpay export
  amount_paid         integer not null default 400000, -- paise
  credit_total        integer not null default 400000, -- paise
  credit_used         integer not null default 0,      -- paise
  credit_balance      integer generated always as (credit_total - credit_used) stored,
  notes               text,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint credit_not_negative check (credit_used >= 0 and credit_used <= credit_total)
);

-- keep updated_at fresh
create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at = now(); return new; end $$;

drop trigger if exists patrons_touch on public.patrons;
create trigger patrons_touch before update on public.patrons
for each row execute function public.touch_updated_at();

-- Security: nobody can read or change this table from the website,
-- except a signed-in patron reading their OWN row (matched by login email).
alter table public.patrons enable row level security;

drop policy if exists "patron reads own row" on public.patrons;
create policy "patron reads own row" on public.patrons
for select to authenticated
using (email = (auth.jwt() ->> 'email'));

-- No insert/update/delete policies: changes happen only in the Supabase
-- dashboard (Table editor) or through server functions.
