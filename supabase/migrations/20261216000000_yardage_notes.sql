-- A player's yardage book: their own notes about a course, a hole or their
-- swing ("Karen, hole 7: wind comes off the left, take the 6"). Private to
-- the player who wrote them. The app writes them on the phone first and
-- syncs here, so the id comes from the phone.

create table if not exists public.yardage_notes (
  id uuid primary key,
  user_id text not null default (auth.uid())::text,
  title text not null check (char_length(title) between 1 and 80),
  body text not null check (char_length(body) between 1 and 1000),
  course_name text check (course_name is null or char_length(course_name) <= 120),
  hole int check (hole is null or hole between 1 and 18),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists yardage_notes_user_idx on public.yardage_notes (user_id, updated_at desc);

alter table public.yardage_notes enable row level security;

drop policy if exists "Players read their notes" on public.yardage_notes;
create policy "Players read their notes" on public.yardage_notes for select
  using (user_id = (select auth.uid())::text);

drop policy if exists "Players write their notes" on public.yardage_notes;
create policy "Players write their notes" on public.yardage_notes for insert
  with check (user_id = (select auth.uid())::text);

drop policy if exists "Players edit their notes" on public.yardage_notes;
create policy "Players edit their notes" on public.yardage_notes for update
  using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);

drop policy if exists "Players delete their notes" on public.yardage_notes;
create policy "Players delete their notes" on public.yardage_notes for delete
  using (user_id = (select auth.uid())::text);

grant select, insert, update, delete on public.yardage_notes to authenticated;
