-- Deviate Society: the numbers on dashboard.html
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql, 08_introductions.sql and 09_opportunities.sql. If 06 is ever run again, run this again after it.
--
-- It also keeps the monthly visitor totals that the team adds from Umami on that page.
-- Every logged-in patron can see the numbers. Only the team can add visitor numbers: admins, and anyone with
-- sees_dashboard = true on their row in "patrons". It gives nothing else: no pinning, no removing, and their posts
-- are not shown as Simeen's.
-- The website gets totals only, never names or emails. Months follow Indian time.

alter table public.patrons add column if not exists sees_dashboard boolean not null default false;

-- BEFORE YOU RUN THIS: put the email you log in to the website with between the quotes.
do $$
declare v_email text := 'YOUR-LOGIN-EMAIL';
begin
  update public.patrons set sees_dashboard = true where email = trim(v_email)::citext;
  if not found then raise exception 'No patron has the email "%". Put the email you log in with in this script, then run it again.', v_email; end if;
  perform 1 from auth.users limit 1;     -- stops here if the script isn't allowed to read logins
  perform 1 from auth.sessions limit 1;
end $$;

create or replace function public.sees_dashboard() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from patrons where id = my_patron_id() and (is_admin or sees_dashboard))
$$;

-- ---------- Patrons who logged in ----------
-- One row for each patron in each month they used the site while logged in, however often they came.
-- Supabase itself keeps only the latest login, so earlier months would be lost without this.
create table if not exists public.patron_months (
  patron_id  bigint not null references public.patrons(id) on delete cascade,
  month      date not null,                   -- the first day of the month
  primary key (month, patron_id)
);
alter table public.patron_months enable row level security;
revoke all on public.patron_months from anon, authenticated;

-- What Supabase still knows about the time before this script.
insert into public.patron_months (patron_id, month)
select distinct p.id, date_trunc('month', x.at at time zone 'Asia/Kolkata')::date
from public.patrons p join auth.users u on u.email = lower(p.email::text)
cross join lateral (select u.last_sign_in_at as at union all select s.refreshed_at at time zone 'UTC' from auth.sessions s where s.user_id = u.id) x
where x.at is not null
on conflict do nothing;

-- The same function as in 06_thinking_aloud.sql, which the website calls whenever a signed-in patron opens Thinking aloud
-- or a page in the patrons' area. It now also notes the month.
create or replace function public.thinking_me() returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_id bigint := my_patron_id();
begin
  if v_id is null then return jsonb_build_object('role', null); end if;
  insert into patron_months (patron_id, month) values (v_id, date_trunc('month', now() at time zone 'Asia/Kolkata')::date) on conflict do nothing;
  return (select jsonb_build_object('role', case when is_admin then 'admin' else 'patron' end, 'name', shown_name(id)) from patrons where id = v_id);
end $$;

-- ---------- Visitors ----------
-- One row a month, added up in the browser from a file exported from Umami (see umami.js). Totals only.
create table if not exists public.visitor_months (
  month        date primary key,              -- the first day of the month
  visitors     int not null,
  views        int not null,
  sources      jsonb not null,                -- { "Instagram": 12 }, in visitors
  pages        jsonb not null,                -- { "/daraz.html": 30 }, in visitors
  clicks       jsonb not null,                -- { "Explore Daraz": 4 }, in presses
  until        timestamptz not null,          -- the latest visit in the file
  uploaded_at  timestamptz not null default now()
);
alter table public.visitor_months enable row level security;
revoke all on public.visitor_months from anon, authenticated;

-- Saves the months in a file. A month that is already here is replaced, unless the file has fewer visits for it:
-- Umami deletes visits after six months, so an old month slowly empties there and must not empty here.
create or replace function public.save_visitor_months(p_months jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not sees_dashboard() then raise exception 'Only the team can add numbers'; end if;
  if jsonb_typeof(p_months) is distinct from 'array' or jsonb_array_length(p_months) > 60 or length(p_months::text) > 200000
    then raise exception 'These numbers could not be read'; end if;
  insert into visitor_months as v (month, visitors, views, sources, pages, clicks, until)
  select (x->>'month' || '-01')::date, (x->>'visitors')::int, (x->>'views')::int, x->'sources', x->'pages', x->'clicks', (x->>'until')::timestamptz
  from jsonb_array_elements(p_months) x
  on conflict (month) do update set visitors = excluded.visitors, views = excluded.views, sources = excluded.sources,
    pages = excluded.pages, clicks = excluded.clicks, until = excluded.until, uploaded_at = now()
  where excluded.views >= v.views;
end $$;

-- ---------- The passbook ----------
-- One row for each time money leaves the corpus. What came in is added up from commission_payments.
-- To add a line: Table Editor > passbook > Insert row. The amount is what was spent, without a minus sign.
create table if not exists public.passbook (
  id          bigint generated always as identity primary key,
  spent_on    date not null,                 -- the page shows the month
  paid_to     text not null,                 -- e.g. 'Razorpay'
  what_for    text not null,
  amount_inr  numeric(12,2) not null check (amount_inr > 0)
);
alter table public.passbook enable row level security;
revoke all on public.passbook from anon, authenticated;

-- All the totals, for patrons. Anyone else gets null.
create or replace function public.dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_month timestamp := date_trunc('month', now() at time zone 'Asia/Kolkata');
begin
  if my_patron_id() is null then return null; end if;
  return (
    with payers as (  -- everyone who has paid, one row per email
      select p.id, p.email, p.is_admin, min(c.payment_date) as since
      from patrons p join commission_payments c on c.patron_id = p.id group by p.id
    ),
    names as (  -- one row per patron, counted by the name on each payment, because some people paid for others with their own email
      -- The same name under the same email counts once. Capitals and extra spaces make no difference.
      select (min(c.payment_date) at time zone 'Asia/Kolkata')::date as joined_on
      from commission_payments c join patrons p on p.id = c.patron_id
      group by c.patron_id, lower(regexp_replace(trim(coalesce(nullif(trim(c.payer_name), ''), p.full_name)), '\s+', ' ', 'g'))
    ),
    did as (  -- everything patrons have added. What the admins add is left out.
      select d.* from (
        select patron_id, 'thoughts' as what, published_at as at from thoughts where published_at is not null and removed_at is null
        union all select patron_id, 'comments', created_at from thought_comments where removed_at is null
        union all select patron_id, 'introductions', created_at from introductions where active
        union all select patron_id, 'offers', created_at from interests where active
      ) d join patrons p on p.id = d.patron_id where not p.is_admin
    ),
    months as (
      select m, m at time zone 'Asia/Kolkata' as a, (m + interval '1 month') at time zone 'Asia/Kolkata' as b
      from generate_series(greatest(v_month - interval '11 months', timestamp '2026-12-01'), v_month, interval '1 month') m
    )
    select jsonb_build_object(
      'team', sees_dashboard(),  -- the page shows them how to add numbers
      'patrons', (select count(*) from names),
      -- Every day from the first payment to the last, by each patron's first payment, so the days add up to the patrons.
      'patron_days', (select coalesce(jsonb_agg(jsonb_build_object('day', g::date, 'joined', (select count(*) from names where joined_on = g::date)) order by g), '[]'::jsonb)
        from (select min(joined_on) as a, max(joined_on) as b from names) r, generate_series(r.a::timestamp, r.b::timestamp, interval '1 day') g),
      'emails', (select count(*) from payers),
      'waitlist', (select count(*) from waitlist),
      'became_patrons', case when sees_dashboard() then (select count(*) from waitlist w join payers y on y.email = w.email and y.since > w.joined_at) end,
      -- Since the start, each patron once.
      'logged_in', (select count(distinct l.patron_id) from patron_months l join payers y on y.id = l.patron_id where not y.is_admin),
      'took_part', (select count(distinct patron_id) from did),
      'thoughts', (select count(*) from did where what = 'thoughts'),
      'comments', (select count(*) from did where what = 'comments'),
      'months', (select jsonb_agg(jsonb_build_object(
          'month', to_char(m, 'YYYY-MM'),
          'waitlist', (select count(*) from waitlist where joined_at >= a and joined_at < b),
          'logged_in', (select count(*) from patron_months l join payers y on y.id = l.patron_id where l.month = m::date and not y.is_admin),
          'took_part', (select count(distinct patron_id) from did where at >= a and at < b),
          'thoughts', (select count(*) from did where what = 'thoughts' and at >= a and at < b),
          'comments', (select count(*) from did where what = 'comments' and at >= a and at < b),
          'introductions', (select count(*) from did where what = 'introductions' and at >= a and at < b),
          'offers', (select count(*) from did where what = 'offers' and at >= a and at < b)
        ) order by m desc) from months),
      'money_in', (select jsonb_build_object('amount', coalesce(sum(amount_inr), 0), 'payments', count(*),
          'since', min(payment_date), 'until', max(payment_date)) from commission_payments),
      'money_out', (select coalesce(jsonb_agg(jsonb_build_object(
          'on', spent_on, 'to', paid_to, 'for', what_for, 'amount', amount_inr) order by spent_on, id), '[]'::jsonb) from passbook),
      'visitors', (select coalesce(jsonb_agg(jsonb_build_object(
          'month', to_char(v.month, 'YYYY-MM'), 'visitors', v.visitors, 'views', v.views,
          'sources', v.sources, 'pages', v.pages, 'clicks', v.clicks, 'until', v.until,
          -- Sign-ups while visits were being counted, so that the two can be compared. Counting began on 24 December 2026.
          'joined', (select count(*) from waitlist w where w.joined_at <= v.until
            and w.joined_at >= greatest(v.month::timestamp at time zone 'Asia/Kolkata', timestamptz '2026-12-24 15:28+00'))
        ) order by v.month desc), '[]'::jsonb) from visitor_months v)
    )
  );
end $$;

revoke all on function public.sees_dashboard(), public.dashboard(), public.save_visitor_months(jsonb) from public, anon, authenticated;
grant execute on function public.dashboard(), public.save_visitor_months(jsonb) to authenticated;

notify pgrst, 'reload schema';
