-- One-time: copy existing Tally sign-ups into public.waitlist.
-- Step A. Run this block to create a private holding table:
create table if not exists public.tally_import (
  submitted_at text,   -- Tally's "Submitted at" column
  full_name    text,
  email        text,
  phone        text
);
alter table public.tally_import enable row level security;

-- Step B. Export the Tally sheet as CSV, keep only those 4 columns, rename the
--         headings to submitted_at, full_name, email, phone, then
--         Table editor > tally_import > Insert > Import data from CSV.

-- Step C. Run this. Oldest sign-up first; emails already on the list are skipped.
insert into public.waitlist (joined_at, full_name, email, phone, source)
select distinct on (lower(trim(email)))
       coalesce(nullif(trim(submitted_at), '')::timestamptz, now()),
       coalesce(nullif(trim(full_name), ''), '(no name)'),
       lower(trim(email)),
       coalesce(nullif(trim(phone), ''), ''),
       'tally'
from public.tally_import
where nullif(trim(email), '') is not null
order by lower(trim(email)), nullif(trim(submitted_at), '')::timestamptz
on conflict (email) do nothing;

select count(*) as on_waitlist from public.waitlist;

-- Step D. When the number looks right:
-- drop table public.tally_import;
