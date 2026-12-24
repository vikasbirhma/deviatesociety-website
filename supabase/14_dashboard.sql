-- Deviate Society: the numbers on dashboard.html
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run.
-- Needs 06_thinking_aloud.sql, 08_introductions.sql and 09_opportunities.sql.
--
-- Admins can open the dashboard, and so can anyone with sees_dashboard = true on their row in "patrons".
-- sees_dashboard gives nothing else: no pinning, no removing, and their posts are not shown as Simeen's.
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

-- All the totals, or null for anyone who may not see them.
create or replace function public.dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_month timestamp := date_trunc('month', now() at time zone 'Asia/Kolkata');
  v_from timestamptz := v_month at time zone 'Asia/Kolkata';  -- when this month began
begin
  if not sees_dashboard() then return null; end if;
  return (
    with payers as (  -- a patron is someone who has paid
      select p.id, p.email, p.is_admin, min(c.payment_date) as since
      from patrons p join commission_payments c on c.patron_id = p.id group by p.id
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
      'patrons', (select count(*) from payers),
      'waitlist', (select count(*) from waitlist),
      -- Only the latest login and the latest use of each login are kept, so this can be known for the current month only.
      -- A browser that stays logged in renews its login when the site is opened, which is what refreshed_at shows.
      'came_back', (select count(*) from payers y where not y.is_admin and exists (
        select 1 from auth.users u where u.email = lower(y.email::text) and (u.last_sign_in_at >= v_from
          or exists (select 1 from auth.sessions s where s.user_id = u.id and s.refreshed_at at time zone 'UTC' >= v_from)))),
      'became_patrons', (select count(*) from waitlist w join payers y on y.email = w.email and y.since > w.joined_at),
      'months', (select jsonb_agg(jsonb_build_object(
          'month', to_char(m, 'YYYY-MM'),
          'waitlist', (select count(*) from waitlist where joined_at >= a and joined_at < b),
          'took_part', (select count(distinct patron_id) from did where at >= a and at < b),
          'thoughts', (select count(*) from did where what = 'thoughts' and at >= a and at < b),
          'comments', (select count(*) from did where what = 'comments' and at >= a and at < b),
          'introductions', (select count(*) from did where what = 'introductions' and at >= a and at < b),
          'offers', (select count(*) from did where what = 'offers' and at >= a and at < b)
        ) order by m desc) from months)
    )
  );
end $$;

revoke all on function public.sees_dashboard(), public.dashboard() from public, anon, authenticated;
grant execute on function public.dashboard() to authenticated;

notify pgrst, 'reload schema';
