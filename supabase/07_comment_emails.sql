-- Deviate Society: email the admin (Simeen) about each new comment and patron conversation
-- Run once in Supabase after 06_thinking_aloud.sql and after deploying the
-- "comment-email" Edge Function (supabase/functions/comment-email). Safe to re-run.
--
-- The database only tells the function which comment is new. The Brevo key lives in
-- the function's secrets, never here.

create extension if not exists pg_net with schema extensions;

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
      url := 'https://akekeyjspwqulnjrsopk.supabase.co/functions/v1/comment-email',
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

notify pgrst, 'reload schema';
