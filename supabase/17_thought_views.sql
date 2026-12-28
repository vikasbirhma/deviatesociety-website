-- Deviate Society: how many times each thought has been read
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to re-run: it keeps the totals.
-- Needs 06_thinking_aloud.sql. It changes no thought, comment or patron.
--
-- Only a total is kept for each thought, nothing about who read it. The browser remembers which thoughts it has
-- already counted (see thought.html). To see every total: Table Editor > thought_views.

create table if not exists public.thought_views (
  thought_id  bigint primary key references public.thoughts(id) on delete cascade,
  views       bigint not null default 0 check (views >= 0)
);

-- Nobody touches the table directly. The website uses only the two functions below, so it can add 1 but never set or lower a total.
alter table public.thought_views enable row level security;
revoke all on public.thought_views from anon, authenticated;

-- Adds 1 to a published thought. An admin's own reading is left out.
create or replace function public.count_view(p_id bigint) returns void
language sql security definer set search_path = public as $$
  insert into thought_views as v (thought_id, views)
  select t.id, 1 from thoughts t
  where t.id = p_id and t.published_at is not null and t.removed_at is null and not is_admin()
  on conflict (thought_id) do update set views = v.views + 1
$$;

-- The totals, for one thought or for all. Everyone gets a total once it reaches 20; an admin always does.
create or replace function public.list_views(p_id bigint default null)
returns table (id bigint, views bigint)
language sql stable security definer set search_path = public as $$
  select v.thought_id, v.views from thought_views v join thoughts t on t.id = v.thought_id
  where (p_id is null or v.thought_id = p_id) and t.published_at is not null and t.removed_at is null
    and (v.views >= 20 or is_admin())
$$;

revoke all on function public.count_view(bigint), public.list_views(bigint) from public, anon, authenticated;
grant execute on function public.count_view(bigint), public.list_views(bigint) to anon, authenticated;

notify pgrst, 'reload schema';
