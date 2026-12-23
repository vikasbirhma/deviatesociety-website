-- Deviate Society: emails
--   1. To the admin (Simeen): each new comment and patron conversation.
--   2. To patrons: a new thought, when Simeen ticks "Email this".
-- Run once in Supabase after 06_thinking_aloud.sql and after deploying the
-- "send-emails" Edge Function (supabase/functions/send-emails). Safe to re-run.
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

-- ========== 2. New thoughts, to patrons ==========
-- One row of settings. It starts in test mode: only admins and the testers listed here get the email.
--   Add a tester (must be a patron):  update email_settings set testers = '{you@example.com}';
--   Start emailing every patron:      update email_settings set send_to = 'patrons';
create table if not exists public.email_settings (
  only_row   boolean primary key default true check (only_row),
  send_to    text not null default 'test' check (send_to in ('test', 'patrons')),
  testers    citext[] not null default '{}',
  daily_max  int not null default 200   -- thought emails in any 24 hours. Brevo's free plan sends 300 a day in all; the rest is for login codes.
);
insert into public.email_settings default values on conflict do nothing;

alter table public.patrons add column if not exists emails_off_at timestamptz;                          -- when they opted out; empty = gets emails
alter table public.patrons add column if not exists emails_on_at timestamptz;                           -- when they last switched them back on
alter table public.patrons add column if not exists email_key uuid not null default gen_random_uuid();  -- the secret in their unsubscribe link
alter table public.thoughts add column if not exists patrons_emailed_at timestamptz;                    -- so patrons get each thought once

-- Who should get which thought. Emptied a little each day if there are more than daily_max.
create table if not exists public.thought_emails (
  thought_id  bigint not null references public.thoughts(id) on delete cascade,
  patron_id   bigint not null references public.patrons(id) on delete cascade,
  queued_at   timestamptz not null default now(),
  sent_at     timestamptz,             -- empty = waiting
  tries       int not null default 0,
  primary key (thought_id, patron_id)
);
create index if not exists thought_emails_sent_idx on public.thought_emails (sent_at);

alter table public.email_settings enable row level security;
alter table public.thought_emails enable row level security;
revoke all on public.email_settings, public.thought_emails from anon, authenticated;

-- Everyone who would get an email right now, except p_not (the writer, who doesn't need one; in test mode they do).
create or replace function public.email_readers(p_not bigint) returns setof bigint
language sql stable security definer set search_path = public as $$
  select p.id from patrons p, email_settings s
  where p.emails_off_at is null and case s.send_to when 'patrons' then p.id <> p_not else p.is_admin or p.email = any (s.testers) end
$$;

-- For the tick box: { test, people }
create or replace function public.email_info() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when is_admin() then jsonb_build_object('test', send_to = 'test',
    'people', (select count(*) from email_readers(my_patron_id()))) end from email_settings
$$;

-- Publishes a thought and lines up its emails. Either both happen or neither does.
create or replace function public.publish_and_email(p_id bigint, p_title text, p_body text,
  p_photo_path text default null, p_photo_alt text default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not is_admin() then raise exception 'Only an admin can do this'; end if;
  v_id := save_thought(p_id, p_title, p_body, p_photo_path, p_photo_alt, true);
  if (select send_to from email_settings) = 'patrons' then
    update thoughts set patrons_emailed_at = now() where id = v_id and patrons_emailed_at is null;
    if not found then raise exception 'Patrons have already been emailed about this thought'; end if;
  end if;
  insert into thought_emails (thought_id, patron_id) select v_id, r from email_readers(my_patron_id()) r on conflict do nothing;
  return v_id;
end $$;

-- Emails that can go out now. Removing the thought, or unsubscribing, takes them off the list.
create or replace function public.waiting_emails() returns setof public.thought_emails
language sql stable security definer set search_path = public as $$
  select e.* from thought_emails e join thoughts t on t.id = e.thought_id join patrons p on p.id = e.patron_id
  where e.sent_at is null and e.tries < 3 and e.queued_at > now() - interval '7 days'
    and t.removed_at is null and p.emails_off_at is null
  order by e.queued_at, e.patron_id
  limit greatest(0, (select daily_max from email_settings) - (select count(*) from thought_emails where sent_at > now() - interval '24 hours'))
$$;

-- Hands the function a few emails at a time. Each is marked as sent before it goes, so nobody gets it twice.
create or replace function public.claim_thought_emails(p_max int default 25) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  perform pg_advisory_xact_lock(724001);  -- one at a time, so the daily limit holds
  with w as (select thought_id, patron_id from waiting_emails() limit least(greatest(p_max, 1), 50)),
  c as (update thought_emails e set sent_at = now(), tries = tries + 1 from w
    where e.thought_id = w.thought_id and e.patron_id = w.patron_id returning e.thought_id, e.patron_id)
  select jsonb_agg(jsonb_build_object('thought_id', t.id, 'patron_id', p.id, 'to', p.email, 'key', p.email_key,
    'name', shown_name(p.id), 'author', shown_name(t.patron_id),
    'photo', t.photo_path, 'photo_alt', t.photo_alt, 'reply_to', a.email, 'title', t.title, 'body', left(t.body, 700), 'more', length(t.body) > 700)) into v
  from c join thoughts t on t.id = c.thought_id join patrons p on p.id = c.patron_id join patrons a on a.id = t.patron_id;
  return coalesce(v, '[]'::jsonb);
end $$;

-- Puts an email back when Brevo refused it. After 3 tries it is left alone.
create or replace function public.release_thought_email(p_thought bigint, p_patron bigint) returns void
language sql security definer set search_path = public as $$
  update thought_emails set sent_at = null where thought_id = p_thought and patron_id = p_patron
$$;

-- The unsubscribe page and My account. The key in the link is the only thing needed, so people don't have to log in.
create or replace function public.set_thought_emails(p_key uuid, p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  update patrons set emails_off_at = case when p_on then null else coalesce(emails_off_at, now()) end,
    emails_on_at = case when p_on then now() else emails_on_at end where email_key = p_key;
  return found;
end $$;

-- Brevo adds its own unsubscribe button and keeps its own list. The function reads that list and passes it in as
-- [{ email, at }]. Whoever is on it is switched off here too. Returned: people who have since switched the emails
-- back on here, so the function can unblock them in Brevo.
create or replace function public.sync_opt_outs(p_list jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  with l as (select (x->>'email')::citext as email, max((x->>'at')::timestamptz) as at from jsonb_array_elements(p_list) x group by 1)
  select coalesce(jsonb_agg(p.email), '[]'::jsonb) into v from patrons p join l on l.email = p.email where p.emails_on_at >= l.at;
  with l as (select (x->>'email')::citext as email, max((x->>'at')::timestamptz) as at from jsonb_array_elements(p_list) x group by 1)
  update patrons p set emails_off_at = l.at from l
    where l.email = p.email and p.emails_off_at is null and (p.emails_on_at is null or p.emails_on_at < l.at);
  return v;
end $$;

-- Every 5 minutes: if anything is waiting, wake the function.
create or replace function public.send_waiting_emails() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from waiting_emails()) then
    perform net.http_post(url := 'https://akekeyjspwqulnjrsopk.supabase.co/functions/v1/send-emails',
      body := jsonb_build_object('kind', 'thoughts'), timeout_milliseconds := 60000);
  end if;
end $$;
select cron.schedule('send-thought-emails', '*/5 * * * *', 'select public.send_waiting_emails()');
-- Every hour: copy opt-outs from Brevo. (This also happens just before each send.)
select cron.schedule('sync-email-opt-outs', '7 * * * *', $$select net.http_post(
  url := 'https://akekeyjspwqulnjrsopk.supabase.co/functions/v1/send-emails', body := '{"kind":"sync"}'::jsonb, timeout_milliseconds := 60000)$$);

revoke all on function public.email_readers(bigint), public.email_info(), public.publish_and_email(bigint, text, text, text, text),
  public.waiting_emails(), public.claim_thought_emails(int), public.release_thought_email(bigint, bigint),
  public.set_thought_emails(uuid, boolean), public.send_waiting_emails(), public.sync_opt_outs(jsonb) from public, anon, authenticated;
grant execute on function public.email_info(), public.publish_and_email(bigint, text, text, text, text) to authenticated;
grant execute on function public.set_thought_emails(uuid, boolean) to anon, authenticated;
grant execute on function public.claim_thought_emails(int), public.release_thought_email(bigint, bigint), public.sync_opt_outs(jsonb) to service_role;

notify pgrst, 'reload schema';
