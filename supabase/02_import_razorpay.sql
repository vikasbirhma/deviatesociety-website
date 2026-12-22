-- Import the Razorpay export into patrons + commission_payments.
--
-- Step A. Run this block on its own to create an empty holding table:
create table if not exists public.razorpay_import (
  payment_date    text,   -- as exported, e.g. 19/12/2026 13:18:42 (India time)
  commission_name text,
  amount_inr      text,
  payment_id      text,
  full_name       text,
  phone           text,
  email           text
);
alter table public.razorpay_import enable row level security;  -- keep it private

-- Step B. Table editor > razorpay_import > Insert > Import data from CSV.
--         Rename the CSV headings to the 7 column names above first.
--         No date conversion or sorting needed.
--
-- Step C. Run everything below.

-- 0. (Optional) See people who entered different phone numbers or names:
select lower(trim(email)) as email,
       string_agg(distinct nullif(trim(phone), ''), ' | ')     as phones,
       string_agg(distinct trim(full_name), ' | ')             as names,
       count(*) as spots
from public.razorpay_import
group by lower(trim(email))
having count(distinct nullif(trim(phone), '')) > 1
    or count(distinct lower(trim(full_name))) > 1;

-- 1. Patrons: go through payments oldest first and add each email;
--    skip it if that email is already there. Earliest payer = id 1,
--    and name/phone come from their FIRST payment.
insert into public.patrons (full_name, phone, email)
select trim(full_name), nullif(trim(phone), ''), lower(trim(email))
from public.razorpay_import
where nullif(trim(email), '') is not null
order by to_timestamp(payment_date, 'DD/MM/YYYY HH24:MI:SS')
on conflict (email) do nothing;

-- 2. Payments: one per Razorpay payment, linked to its patron, oldest first.
--    The name and phone typed on EACH payment are kept, so nothing is lost.
insert into public.commission_payments (patron_id, commission_name, payment_id, amount_inr, payment_date, payer_name, payer_phone)
select p.id,
       trim(r.commission_name),
       trim(r.payment_id),
       replace(trim(r.amount_inr), ',', '')::numeric,
       to_timestamp(r.payment_date, 'DD/MM/YYYY HH24:MI:SS')::timestamp at time zone 'Asia/Kolkata',
       trim(r.full_name),
       nullif(trim(r.phone), '')
from public.razorpay_import r
join public.patrons p on p.email = lower(trim(r.email))
order by to_timestamp(r.payment_date, 'DD/MM/YYYY HH24:MI:SS')
on conflict (payment_id) do nothing;

-- 3. Check: payments should equal the rows in your CSV, patrons the unique emails.
select (select count(*) from public.commission_payments) as payments,
       (select count(*) from public.patrons)             as patrons;

-- 4. When the numbers look right, remove the holding table:
-- drop table public.razorpay_import;
