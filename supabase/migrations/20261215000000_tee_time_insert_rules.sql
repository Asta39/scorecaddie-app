-- Close the open insert rules on casual tee-time bookings, and bring this
-- repo in line with fixes already made to production from scorecaddie-portals.
--
-- Safe to re-run: every statement is idempotent.

-- ── 1. Casual tee times: book only for yourself ──────────────────────────────
-- 20260630200000 let any signed-in user insert a booking under any player_id
-- and add players to anybody's booking (WITH CHECK (true)). The app books
-- for the signed-in golfer (player_id = auth.uid()) and then adds that golfer
-- and their friends or guests to the booking it just made
-- (lib/screens/rounds/casual_booking_screen.dart). Allow exactly that.
-- Reminder pushes and the portal write with the service role, which RLS
-- doesn't apply to.

drop policy if exists "Authenticated users can insert bookings" on public.casual_tee_time_bookings;
drop policy if exists "Players book for themselves" on public.casual_tee_time_bookings;
create policy "Players book for themselves" on public.casual_tee_time_bookings
  for insert to authenticated
  with check (player_id::text = (select auth.uid())::text);

drop policy if exists "Authenticated users can insert players" on public.casual_tee_time_players;
drop policy if exists "Bookers add players to their own booking" on public.casual_tee_time_players;
create policy "Bookers add players to their own booking" on public.casual_tee_time_players
  for insert to authenticated
  with check (
    exists (
      select 1 from public.casual_tee_time_bookings b
      where b.id = casual_tee_time_players.booking_id
        and b.player_id::text = (select auth.uid())::text
    )
  );


-- ── 2. Already live: repeated so this repo matches production ────────────────
-- 20260425000000 disabled RLS on the course tables and nothing in this repo
-- turned it back on. scorecaddie-portals 20260723100000_course_scorecard_editor
-- re-enabled it in production with read and club-admin write policies; the
-- owner policies for custom courses come from 20260921100000 here.
alter table public."Course" enable row level security;
alter table public."Tee" enable row level security;
alter table public."CourseHole" enable row level security;

-- 20260628150000 let any signed-in user write any club's posts.
-- scorecaddie-portals 20260720123752_fix_club_posts_rls dropped these in
-- production and scoped writes to the club's admins.
drop policy if exists "Authenticated users can create posts" on public.club_posts;
drop policy if exists "Authenticated users can update posts" on public.club_posts;
drop policy if exists "Authenticated users can delete posts" on public.club_posts;

-- Golfers' emails: scorecaddie-portals 20260929200000_user_private_columns
-- replaced the table-wide SELECT on "User" with a column list that leaves
-- out email, firebaseUid and currentBookingId. Not repeated here: it builds
-- the grant from the live column list and belongs to one place.
