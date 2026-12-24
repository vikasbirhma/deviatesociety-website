-- Deviate Society: emails
--   1. To the admin (Simeen): each new comment and patron conversation.
--   2. To patrons: one email a week with Simeen's thoughts, Saturdays at 11am India time.
-- Run once in Supabase after 12_email_notifications_permission.sql and after deploying the
-- "send-emails" Edge Function (supabase/functions/send-emails). Safe to re-run.
-- Who may get the weekly email is decided by email_notifications_permission.allowed.
--
-- The database only tells the function that something is waiting. The Brevo key lives in
-- the function's secrets, never here.

create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;

-- ========== 1. Comments, to the admin ==========
-- Only comments written from now on send an email.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'thought_comments' and column_name = 'emailed_at') then
    alter table public.thought_comments add column emailed_at timestamptz;
    alter table public.thoughts add column if not exists emailed_at timestamptz;
    update public.thought_comments set emailed_at = now();
    update public.thoughts set emailed_at = now();
  end if;
end $$;

-- Hands out the details of each new comment exactly once, so calling the function again can't send a second email.
create or replace function public.claim_comment_email(p_kind text, p_id bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if p_kind = 'comment' then
    with c as (update thought_comments set emailed_at = now()
      where id = p_id and emailed_at is null and patron_id in (select id from patrons where not is_admin) and removed_at is null returning *)
    select jsonb_build_object('name', shown_name(c.patron_id), 'body', left(c.body, 4000), 'thought_id', t.id,
      'about', coalesce(t.title, left(t.body, 80)), 'reply', c.parent_id is not null) into v
    from c join thoughts t on t.id = c.thought_id;
  elsif p_kind = 'conversation' then
    with t as (update thoughts set emailed_at = now()
      where id = p_id and emailed_at is null and patron_id in (select id from patrons where not is_admin) and removed_at is null returning *)
    select jsonb_build_object('name', shown_name(t.patron_id), 'body', left(t.body, 4000), 'thought_id', t.id,
      'about', coalesce(t.title, left(t.body, 80)), 'reply', false) into v from t;
  end if;
  if v is null then return null; end if;
  -- One email goes out, to the first admin.
  return v || jsonb_build_object('to', (select email from patrons where is_admin order by id limit 1));
end $$;
revoke all on function public.claim_comment_email(text, bigint) from public, anon, authenticated;
grant execute on function public.claim_comment_email(text, bigint) to service_role;

create or replace function public.tell_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from patrons where id = new.patron_id and not is_admin) then
    perform net.http_post(
      url := 'https://akekeyjspwqulnjrsopk.supabase.co/functions/v1/send-emails',
      body := jsonb_build_object('kind', tg_argv[0], 'id', new.id));
  end if;
  return new;
exception when others then
  raise warning 'comment email not sent: %', sqlerrm;  -- never lose a comment because of an email
  return new;
end $$;
revoke all on function public.tell_admin() from public, anon, authenticated;

drop trigger if exists tell_admin_comment on public.thought_comments;
create trigger tell_admin_comment after insert on public.thought_comments for each row execute function public.tell_admin('comment');
drop trigger if exists tell_admin_conversation on public.thoughts;
create trigger tell_admin_conversation after insert on public.thoughts for each row execute function public.tell_admin('conversation');

-- ========== 2. The weekly email, to patrons ==========
-- One row of settings. The weekly email is OFF until you switch it on.
--   Send yourself a test now:   update email_settings set testers = '{you@example.com}';  then  select send_test_email();
--   Switch it on:               update email_settings set weekly_on = true;
--   Switch it off:              update email_settings set weekly_on = false;
create table if not exists public.email_settings (
  only_row         boolean primary key default true check (only_row),
  weekly_on        boolean not null default false,
  include_patrons  boolean not null default false,  -- true = patrons' own thoughts go in the email too
  include_waitlist boolean not null default false,  -- true = people on the waitlist who allow our weekly emails get it too
  testers          citext[] not null default '{}',  -- who gets test emails, besides admins (they must be patrons or on the waitlist)
  daily_max        int not null default 250         -- weekly emails in any 24 hours. Brevo's free plan sends 300 a day in all; the rest is for login codes.
);
insert into public.email_settings default values on conflict do nothing;

-- One row per weekly email, and one per person it goes to.
create table if not exists public.weekly_emails (
  id        bigint generated always as identity primary key,
  made_at   timestamptz not null default now(),
  test      boolean not null default false,
  thoughts  bigint[] not null                -- which thoughts are in it
);
create table if not exists public.weekly_email_people (
  weekly_id  bigint not null references public.weekly_emails(id) on delete cascade,
  email      citext not null references public.email_notifications_permission(email) on update cascade on delete cascade,
  sent_at    timestamptz,                    -- empty = waiting
  tries      int not null default 0,
  primary key (weekly_id, email)
);
create index if not exists weekly_email_people_sent_idx on public.weekly_email_people (sent_at);

-- Opt-outs made with Brevo's own unsubscribe button that we have already copied. Each one switches the person off
-- once, so it can't undo a later choice they make on our page.
create table if not exists public.brevo_opt_outs (
  email       citext primary key,
  blocked_at  timestamptz not null
);

alter table public.email_settings enable row level security;
alter table public.brevo_opt_outs enable row level security;
alter table public.weekly_emails enable row level security;
alter table public.weekly_email_people enable row level security;
revoke all on public.email_settings, public.weekly_emails, public.weekly_email_people, public.brevo_opt_outs from anon, authenticated;

-- Everyone who allows our weekly emails, once each. Someone who is a patron and on the waitlist counts as a patron.
create or replace function public.weekly_people() returns table (email citext, link_key uuid, name text, is_patron boolean, is_admin boolean)
language sql stable security definer set search_path = public as $$
  select e.email, e.link_key, coalesce(shown_name(p.id), initcap(split_part(trim(w.full_name), ' ', 1))), p.id is not null, coalesce(p.is_admin, false)
  from email_notifications_permission e left join patrons p on p.email = e.email left join waitlist w on w.email = e.email
  where e.allowed and (p.id is not null or w.email is not null)
$$;

-- Puts together an email from the thoughts published after p_since. Returns how many people it is for; 0 = no thoughts, no email.
create or replace function public.make_weekly_email(p_since timestamptz, p_test boolean) returns int
language plpgsql security definer set search_path = public as $$
declare v_thoughts bigint[]; v_id bigint; v_people int;
begin
  select array_agg(t.id order by t.published_at) into v_thoughts
  from thoughts t join patrons w on w.id = t.patron_id, email_settings s
  where t.published_at > p_since and t.published_at <= now() and t.removed_at is null and (w.is_admin or s.include_patrons);
  if v_thoughts is null then return 0; end if;
  insert into weekly_emails (test, thoughts) values (p_test, v_thoughts) returning id into v_id;
  insert into weekly_email_people (weekly_id, email)
    select v_id, p.email from weekly_people() p, email_settings s
    where case when p_test then p.is_admin or p.email = any (s.testers) else p.is_patron or s.include_waitlist end;
  get diagnostics v_people = row_count;
  return v_people;
end $$;

-- Saturday's job. Covers everything since the last weekly email, and never runs twice on one day.
create or replace function public.run_weekly_email() returns int
language plpgsql security definer set search_path = public as $$
declare v_last timestamptz := (select max(made_at) from weekly_emails where not test); v_people int;
begin
  if not (select weekly_on from email_settings) or v_last > now() - interval '20 hours' then return 0; end if;
  v_people := make_weekly_email(greatest(v_last, now() - interval '8 days'), false);
  perform send_waiting_emails();
  return v_people;
end $$;

-- A test you can run any time: the last 7 days of thoughts, only to admins and testers.
create or replace function public.send_test_email() returns text
language plpgsql security definer set search_path = public as $$
declare v_people int := make_weekly_email(now() - interval '7 days', true);
begin
  if v_people = 0 then return 'Nothing to send: no thoughts in the last 7 days, or nobody to send to.'; end if;
  perform send_waiting_emails();
  return 'Test email on its way to ' || v_people || case when v_people = 1 then ' person' else ' people' end;
end $$;

-- The thoughts in one email, in brief. Removed ones drop out, even at the last minute.
create or replace function public.weekly_thoughts(p_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'body', left(t.body, 320), 'author', shown_name(t.patron_id),
    'comments', (select count(*) from thought_comments c where c.thought_id = t.id and c.removed_at is null)) order by t.published_at)
  from weekly_emails e join thoughts t on t.id = any (e.thoughts) where e.id = p_id and t.removed_at is null
$$;

-- Emails that can go out now. Opting out takes someone off the list. Anything 3 days late is dropped.
create or replace function public.waiting_emails() returns setof public.weekly_email_people
language sql stable security definer set search_path = public as $$
  select q.* from weekly_email_people q join weekly_emails e on e.id = q.weekly_id join weekly_people() p on p.email = q.email
  where q.sent_at is null and q.tries < 3 and e.made_at > now() - interval '3 days'
    and exists (select 1 from thoughts t where t.id = any (e.thoughts) and t.removed_at is null)
  order by e.made_at, p.is_admin desc, p.is_patron desc, q.email
  limit greatest(0, (select daily_max from email_settings) - (select count(*) from weekly_email_people where sent_at > now() - interval '24 hours'))
$$;

-- Hands the function a few emails at a time. Each is marked as sent before it goes, so nobody gets it twice.
create or replace function public.claim_weekly_emails(p_max int default 25) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  perform pg_advisory_xact_lock(724001);  -- one at a time, so the daily limit holds
  with w as (select weekly_id, email from waiting_emails() limit least(greatest(p_max, 1), 50)),
  c as (update weekly_email_people q set sent_at = now(), tries = tries + 1 from w
    where q.weekly_id = w.weekly_id and q.email = w.email returning q.weekly_id, q.email),
  b as (select id, test, weekly_thoughts(id) as thoughts from weekly_emails where id in (select weekly_id from c)),
  a as (select id, email from patrons where is_admin order by id limit 1)  -- it comes from Simeen
  select jsonb_agg(jsonb_build_object('weekly_id', b.id, 'to', p.email, 'key', p.link_key, 'name', p.name, 'patron', p.is_patron,
    'from', shown_name(a.id), 'reply_to', a.email, 'test', b.test, 'thoughts', b.thoughts)) into v
  from c join b on b.id = c.weekly_id join weekly_people() p on p.email = c.email cross join a;
  return coalesce(v, '[]'::jsonb);
end $$;

-- Puts an email back when Brevo refused it. After 3 tries it is left alone.
create or replace function public.release_weekly_email(p_weekly bigint, p_email text) returns void
language sql security definer set search_path = public as $$
  update weekly_email_people set sent_at = null where weekly_id = p_weekly and email = p_email::citext
$$;

-- Brevo adds its own unsubscribe button and keeps its own list. The function reads that list and passes it in as
-- [{ email, at }]. A new opt-out switches the person off in email_notifications_permission. Returned: people whose
-- opt-out we had already copied and who have allowed the emails again since, so the function can unblock them in Brevo.
create or replace function public.sync_opt_outs(p_list jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_new citext[]; v_unblock jsonb;
begin
  perform pg_advisory_xact_lock(724002);  -- one at a time
  with l as (select (x->>'email')::citext as email, max((x->>'at')::timestamptz) as at from jsonb_array_elements(p_list) x group by 1),
  n as (insert into brevo_opt_outs as b (email, blocked_at) select email, at from l
    on conflict (email) do update set blocked_at = excluded.blocked_at where b.blocked_at < excluded.blocked_at returning email)
  select coalesce(array_agg(email), '{}') into v_new from n;
  update email_notifications_permission set allowed = false where email = any (v_new);
  select coalesce(jsonb_agg(e.email), '[]'::jsonb) into v_unblock from email_notifications_permission e
    where e.allowed and e.email in (select (x->>'email')::citext from jsonb_array_elements(p_list) x);
  return v_unblock;
end $$;

-- If anything is waiting, wake the function.
create or replace function public.send_waiting_emails() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from waiting_emails()) then
    perform net.http_post(url := 'https://akekeyjspwqulnjrsopk.supabase.co/functions/v1/send-emails',
      body := jsonb_build_object('kind', 'weekly'), timeout_milliseconds := 60000);
  end if;
end $$;

-- The clock. Times are in UTC: 05:30 on day 6 is Saturday 11:00 in India.
select cron.schedule('weekly-email', '30 5 * * 6', 'select public.run_weekly_email()');
-- Every 5 minutes: try again if something is still waiting.
select cron.schedule('send-waiting-emails', '*/5 * * * *', 'select public.send_waiting_emails()');
-- Every hour: copy opt-outs from Brevo. (This also happens just before each send.)
select cron.schedule('sync-email-opt-outs', '7 * * * *', $$select net.http_post(
  url := 'https://akekeyjspwqulnjrsopk.supabase.co/functions/v1/send-emails', body := '{"kind":"sync"}'::jsonb, timeout_milliseconds := 60000)$$);

revoke all on function public.make_weekly_email(timestamptz, boolean), public.run_weekly_email(), public.send_test_email(), public.weekly_thoughts(bigint),
  public.waiting_emails(), public.claim_weekly_emails(int), public.release_weekly_email(bigint, text),
  public.weekly_people(), public.send_waiting_emails(), public.sync_opt_outs(jsonb) from public, anon, authenticated;
grant execute on function public.claim_weekly_emails(int), public.release_weekly_email(bigint, text), public.sync_opt_outs(jsonb) to service_role;

notify pgrst, 'reload schema';
