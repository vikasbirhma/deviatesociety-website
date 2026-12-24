-- Deviate Society: the numbers on dashboard.html ("Our numbers")
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql, 08_introductions.sql and 09_opportunities.sql. If 06 is ever run again, run this again after it.
--
-- Every logged-in patron can see the numbers. The website gets totals only, never names or emails. Months follow Indian time.
-- Visits and spending are added here in Supabase, in the tables umami_visits and passbook.

-- ---------- Patrons who logged in ----------
-- One row for each patron on each day they used the site while logged in: the day they log in, and any later day they come
-- back still logged in. Supabase itself keeps only the latest login, so earlier ones would be lost without this.
create table if not exists public.patron_logins (
  patron_id  bigint not null references public.patrons(id) on delete cascade,
  login_date date not null,                   -- the day in India
  primary key (login_date, patron_id)
);
alter table public.patron_logins enable row level security;
revoke all on public.patron_logins from anon, authenticated;

-- Everyone who logged in before this script. Logins began in December 2026, so the latest login is all we need.
insert into public.patron_logins (patron_id, login_date)
select p.id, (u.last_sign_in_at at time zone 'Asia/Kolkata')::date
from public.patrons p join auth.users u on u.email = lower(p.email::text)
where u.last_sign_in_at is not null
on conflict do nothing;

-- The same function as in 06_thinking_aloud.sql, which the website calls whenever a signed-in patron opens Thinking aloud
-- or a page in the patrons' area. It now also notes the day.
create or replace function public.thinking_me() returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_id bigint := my_patron_id();
begin
  if v_id is null then return jsonb_build_object('role', null); end if;
  insert into patron_logins (patron_id, login_date) values (v_id, (now() at time zone 'Asia/Kolkata')::date) on conflict do nothing;
  return (select jsonb_build_object('role', case when is_admin then 'admin' else 'patron' end, 'name', shown_name(id)) from patrons where id = v_id);
end $$;

-- ---------- Visitors ----------
-- Umami's own file goes in here. Each month: in Umami, Settings > Data > Export. Then in Supabase,
-- Table Editor > umami_visits > Insert > Import data from CSV, and choose website_event.csv.
-- The columns have the same names as in the file.
create table if not exists public.umami_visits (
  website_id text, session_id text, visit_id text, event_id text primary key, hostname text, browser text,
  os text, device text, screen text, language text, country text, region text,
  city text, url_path text, url_query text, utm_source text, utm_medium text, utm_campaign text,
  utm_content text, utm_term text, referrer_path text, referrer_query text, referrer_domain text, page_title text,
  gclid text, fbclid text, msclkid text, ttclid text, li_fat_id text, twclid text,
  lcp text, inp text, cls text, fcp text, ttfb text, event_type text,
  event_name text, tag text, distinct_id text, created_at text, job_id text
);
alter table public.umami_visits enable row level security;
revoke all on public.umami_visits from anon, authenticated;

-- The file always holds every visit Umami still has, so most of it is here already. This skips those, and the test visit
-- from the day counting began. It keeps only what the numbers need: no city, browser or device.
create or replace function public.tidy_umami_visit() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.website_id is distinct from '9db4a1d6-e41a-43c8-b4b2-20f673e0765c' then raise exception 'This file is from another website in Umami'; end if;
  if new.utm_source = 'setup-test' or exists (select 1 from umami_visits where event_id = new.event_id) then return null; end if;
  perform new.created_at::timestamp;  -- stops the import if the date can't be read
  return jsonb_populate_record(null::umami_visits, jsonb_build_object('website_id', new.website_id, 'session_id', new.session_id, 'event_id', new.event_id, 'url_path', new.url_path, 'utm_source', new.utm_source, 'referrer_domain', new.referrer_domain, 'event_type', new.event_type, 'event_name', new.event_name, 'created_at', new.created_at));
end $$;
drop trigger if exists tidy_umami_visit on public.umami_visits;
create trigger tidy_umami_visit before insert on public.umami_visits for each row execute function public.tidy_umami_visit();

-- The visits added up, one row a month. A visitor is one person's device in one month, as Umami counts it.
-- Sources and pages count visitors; clicks count presses of the buttons on the home page.
create or replace view public.visitor_totals with (security_invoker = true) as
with visits as (
  select date_trunc('month', created_at::timestamp at time zone 'UTC' at time zone 'Asia/Kolkata')::date as month,
    created_at::timestamp at time zone 'UTC' as at, session_id as who, event_type = '1' as opened, left(url_path, 80) as page, substr(event_name, 7) as click,
    nullif(regexp_replace(lower(coalesce(nullif(utm_source, ''),
      case when referrer_domain !~ '(^|\.)deviatesociety\.com$|^vikasbirhma\.github\.io$' then referrer_domain end)), '^www\.', ''), '') as came
  from umami_visits
  where event_type = '1' or (event_type = '2' and event_name like 'Home: %')
),
people as (  -- each visitor once a month, with the first place we know they came from
  select month, who, (array_agg(came order by at) filter (where came is not null))[1] as came from visits group by month, who
),
counted as (
  select month, 'sources' as what, case when came is null then 'Direct or unknown'
      when came ~ 'instagram' then 'Instagram' when came ~ 'substack' then 'Substack' when came ~ 'whatsapp|^wa\.me$' then 'WhatsApp'
      when came ~ '(^|\.)google\.' then 'Google' when came ~ 'facebook|^fb$' then 'Facebook' when came ~ 'linkedin|^lnkd\.in$' then 'LinkedIn'
      else left(came, 40) end as name, count(*) as n
    from people group by month, name
  union all select month, 'pages', page, count(distinct who) from visits where opened group by month, page
  union all select month, 'clicks', click, count(*) from visits where not opened group by month, click
),
lists as (select month, what, jsonb_object_agg(name, n) as list from counted group by month, what)
select month, count(distinct who) as visitors, count(*) filter (where opened) as views, max(at) as until,
  coalesce((select list from lists l where l.month = v.month and what = 'sources'), '{}') as sources,
  coalesce((select list from lists l where l.month = v.month and what = 'pages'), '{}') as pages,
  coalesce((select list from lists l where l.month = v.month and what = 'clicks'), '{}') as clicks
from visits v group by month;
revoke all on public.visitor_totals from anon, authenticated;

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
      select p.id, p.is_admin from patrons p where exists (select 1 from commission_payments c where c.patron_id = p.id)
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
      'patrons', (select count(*) from names),
      -- Every day from the first payment to the last, by each patron's first payment, so the days add up to the patrons.
      'patron_days', (select coalesce(jsonb_agg(jsonb_build_object('day', g::date, 'joined', (select count(*) from names where joined_on = g::date)) order by g), '[]'::jsonb)
        from (select min(joined_on) as a, max(joined_on) as b from names) r, generate_series(r.a::timestamp, r.b::timestamp, interval '1 day') g),
      'emails', (select count(*) from payers),
      'waitlist', (select count(*) from waitlist),
      -- Since the start, each patron once.
      'logged_in', (select count(distinct l.patron_id) from patron_logins l join payers y on y.id = l.patron_id where not y.is_admin),
      'took_part', (select count(distinct patron_id) from did),
      'thoughts', (select count(*) from did where what = 'thoughts'),
      'comments', (select count(*) from did where what = 'comments'),
      'months', (select jsonb_agg(jsonb_build_object(
          'month', to_char(m, 'YYYY-MM'),
          'waitlist', (select count(*) from waitlist where joined_at >= a and joined_at < b),
          'logged_in', (select count(distinct l.patron_id) from patron_logins l join payers y on y.id = l.patron_id where l.login_date >= m::date and l.login_date < (m + interval '1 month')::date and not y.is_admin),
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
        ) order by v.month desc), '[]'::jsonb) from visitor_totals v)
    )
  );
end $$;

revoke all on function public.dashboard(), public.tidy_umami_visit() from public, anon, authenticated;
grant execute on function public.dashboard() to authenticated;

notify pgrst, 'reload schema';
