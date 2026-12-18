-- Checks supabase/migrations/20261218235900_club_id_reference_clubs.sql on the throwaway database
-- left by the reciprocal play tests (run_reciprocal_play_test.sh), from the
-- repo root. -v uuid_tables=false builds competitions and club_posts as the
-- app migrations do (text, referencing "Course"); true builds them as the
-- portal does and production's policies imply (uuid, referencing clubs).

\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
\set draft `cat supabase/migrations/20261218235900_club_id_reference_clubs.sql`
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- ── The tables and readers the draft changes, as they stand before it ──────
\if :uuid_tables
create table public.competitions (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  name text not null default 'Monthly Medal',
  competition_type text not null default 'stableford',
  start_date date not null default current_date + 30,
  rules_config jsonb default '{}'
);
create table public.club_posts (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  title text not null default 'News',
  content text not null default 'Body'
);
\else
create table public.competitions (
  id uuid primary key default gen_random_uuid(),
  club_id text not null references public."Course"(id) on delete cascade,
  name text not null default 'Monthly Medal',
  competition_type text not null default 'stableford',
  start_date date not null default current_date + 30,
  rules_config jsonb default '{}'
);
create table public.club_posts (
  id uuid primary key default gen_random_uuid(),
  club_id text not null references public."Course"(id) on delete cascade,
  title text not null default 'News',
  content text not null default 'Body'
);
\endif
create table public.competition_entries (
  id uuid primary key default gen_random_uuid(),
  competition_id uuid references public.competitions(id) on delete cascade,
  playing_handicap numeric
);
create table public."CourseHole" ("courseId" text, "holeNumber" int, par int, "handicapIndex" int);
create table public.starting_sheets (
  id uuid primary key default gen_random_uuid(),
  competition_id uuid references public.competitions(id) on delete cascade,
  tee_time time, tee_number int, group_number int
);
\i supabase/migrations/20260630010000_tee_time_lock_rule.sql

-- player_home_club and get_user_home_club as 20260614000000 and
-- 20260630100000 made them.
create or replace view player_home_club as
select u.id as player_id, u.name as full_name, u."handicapIndex" as handicap_index,
       pcm.club_id as home_club_id, c.name as home_club_name
from public."User" u
left join player_club_memberships pcm on pcm.player_id = u.id and pcm.is_home_club = true and pcm.status = 'active'
left join public."Course" c on c.id = pcm.club_id::text;
alter view public.player_home_club set (security_invoker = true);

create or replace function get_user_home_club(p_user_id text) returns text as $$
declare v_club_name text;
begin
  select c.name into v_club_name
  from public.player_club_memberships pcm
  join public."Course" c on c.id = pcm.club_id::text
  where pcm.player_id = p_user_id and pcm.status = 'active'
  order by case when pcm.membership_type = 'full' then 1 else 2 end, pcm.created_at asc
  limit 1;
  return coalesce(v_club_name, 'No Home Club');
end;
$$ language plpgsql;

-- ── 1. Rows that are not clubs ids stop the draft ───────────────────────────
\if :uuid_tables
\else
insert into public.competitions (club_id) values ('karen-cc');
select t_ok(t_err(:'draft') like 'competitions has club_id values that are not clubs ids%',
            'club_id draft: a competition holding a Course id stops it');
select t_ok(exists (select 1 from pg_constraint where conname = 'competitions_club_id_fkey'),
            'club_id draft: a stopped run changes nothing');
delete from public.competitions;
\endif
-- Any notice left holding a Course id (the reciprocal test's fallback check
-- leaves one where notices are text) stops it too.
select exists (select 1 from public.admin_notifications where club_id::text !~ '^[0-9a-f-]{36}$') as course_notices \gset
\if :course_notices
select t_ok(t_err(:'draft') like 'admin_notifications has club_id values that are not clubs ids%',
            'club_id draft: a notice holding a Course id stops it');
delete from public.admin_notifications where club_id::text !~ '^[0-9a-f-]{36}$';
\endif

-- ── 2. It applies, and again ────────────────────────────────────────────────
select t_ok(e is null, 'club_id draft: applies' || coalesce(': ' || e, '')) from (select t_err(:'draft') as e) x;
select t_ok(e is null, 'club_id draft: applies a second time' || coalesce(': ' || e, '')) from (select t_err(:'draft') as e) x;

-- A reader that no longer reads "Course" is left as it is (production's
-- player_home_club, for one, differs from the repo's).
create or replace view public.player_home_club with (security_invoker = true) as
select u.id as player_id, u.name as full_name, u."handicapIndex" as handicap_index,
       pcm.club_id as home_club_id, c.name || '' as home_club_name
from public."User" u
left join public.player_club_memberships pcm on pcm.player_id = u.id and pcm.is_home_club and pcm.status = 'active'
left join public.clubs c on c.id::text = pcm.club_id::text;
select t_err(:'draft');
select t_ok(pg_get_viewdef('public.player_home_club'::regclass) ~ $$\|\| ''$$,
            'club_id draft: leaves a home club view that already reads clubs alone');

select t_ok(not exists (
  select 1 from pg_constraint
  where confrelid = 'public."Course"'::regclass
    and conrelid in ('public.competitions'::regclass, 'public.club_posts'::regclass, 'public.admin_notifications'::regclass)
), 'club_id draft: no club_id references "Course" any more');

do $$
declare
  t text;
  ty text;
begin
  foreach t in array array['competitions', 'club_posts', 'admin_notifications'] loop
    select data_type into ty from information_schema.columns
    where table_schema = 'public' and table_name = t and column_name = 'club_id';
    if ty = 'uuid' then
      perform t_ok((select count(*) from pg_constraint
                    where conrelid = format('public.%I', t)::regclass and contype = 'f'
                      and confrelid = 'public.clubs'::regclass) = 1,
                   format('club_id draft: %s (uuid) has exactly one key to clubs', t));
    else
      perform t_ok(exists (select 1 from pg_constraint where conname = t || '_club_id_is_uuid')
                   and exists (select 1 from pg_trigger
                               where tgrelid = format('public.%I', t)::regclass and tgname = 'club_id_names_club'),
                   format('club_id draft: %s (text) has the uuid check and the clubs trigger', t));
    end if;
  end loop;
end $$;

-- ── 3. Writes ───────────────────────────────────────────────────────────────
select t_ok(t_err($$insert into public.competitions (club_id) values ('00000000-0000-0000-0000-0000000000c1')$$) is null,
            'club_id draft: a competition at a club saves');
select t_ok(t_err($$insert into public.club_posts (club_id) values ('00000000-0000-0000-0000-0000000000c1')$$) is null,
            'club_id draft: a post at a club saves');
select t_ok(t_err($$insert into public.competitions (club_id) values ('00000000-0000-0000-0000-00000000ffff')$$) is not null,
            'club_id draft: a uuid that names no club is refused');
select t_ok(t_err($$insert into public.club_posts (club_id) values ('karen-cc')$$) is not null,
            'club_id draft: a Course id is refused');
select t_ok(t_err($$insert into public.admin_notifications (club_id, title, message) values ('karen-cc', 't', 'm')$$) is not null,
            'club_id draft: a notice with a Course id is refused');

-- ── 4. Deleting a club removes its rows, as the "Course" reference did ──────
insert into public.clubs (id, name) values ('00000000-0000-0000-0000-0000000000d9', 'Closing Club');
insert into public.competitions (club_id) values ('00000000-0000-0000-0000-0000000000d9');
insert into public.club_posts (club_id) values ('00000000-0000-0000-0000-0000000000d9');
insert into public.admin_notifications (club_id, title, message) values ('00000000-0000-0000-0000-0000000000d9', 't', 'm');
delete from public.clubs where id = '00000000-0000-0000-0000-0000000000d9';
select t_ok(not exists (select 1 from public.competitions where club_id::text = '00000000-0000-0000-0000-0000000000d9')
            and not exists (select 1 from public.club_posts where club_id::text = '00000000-0000-0000-0000-0000000000d9')
            and not exists (select 1 from public.admin_notifications where club_id::text = '00000000-0000-0000-0000-0000000000d9'),
            'club_id draft: deleting a club removes its competitions, posts and notices');

-- ── 5. Home club readers name the club from clubs ───────────────────────────
update public."Course" set name = 'Karen (course row)' where id = 'karen-cc';
select t_ok((select home_club_name from public.player_home_club where player_id = t_id('wanjiru')::text) = 'Karen Country Club',
            'club_id draft: player_home_club names the club from clubs');
select t_ok(public.get_user_home_club(t_id('wanjiru')::text) = 'Karen Country Club',
            'club_id draft: get_user_home_club names the club from clubs');
update public."Course" set name = 'Karen Country Club' where id = 'karen-cc';

-- ── 6. Scoring finds the holes through the club's course ────────────────────
-- Playing handicap 1: the stroke goes on stroke index 1, which is hole 2
-- here. Found: hole 1 net 7 (0 pts) + hole 2 net 4 (2 pts) = 2. Not found
-- (stroke index falls back to the hole number): 0 + 1 = 1.
insert into public."CourseHole" values ('karen-cc', 1, 4, 18), ('karen-cc', 2, 4, 1);
insert into public.competitions (id, club_id) values ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000c1');
insert into public.competition_entries (id, competition_id, playing_handicap)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e1', 1);
select t_ok((select r.stableford_points
             from public.calculate_competition_score(
               '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000f1', 'x',
               '[{"hole": 1, "strokes": 7, "par": 4}, {"hole": 2, "strokes": 5, "par": 4}]'::jsonb)
               as r(gross_score int, net_score numeric, stableford_points int)) = 2,
            'club_id draft: scoring uses the stroke index of the club''s course');

-- ── 7. The starting-sheet lock lets the club's admins through ───────────────
update public.competitions set start_date = current_date where id = '00000000-0000-0000-0000-0000000000e1';
select t_as('wanjiru');
select t_ok(t_err($$insert into public.starting_sheets (competition_id, tee_time, tee_number, group_number)
                    values ('00000000-0000-0000-0000-0000000000e1', '08:00', 1, 1)$$) like 'Starting sheet modifications are closed%',
            'club_id draft: a member can''t add to a locked starting sheet');
select t_as('karen_admin');
select t_ok(t_err($$insert into public.starting_sheets (competition_id, tee_time, tee_number, group_number)
                    values ('00000000-0000-0000-0000-0000000000e1', '08:00', 1, 1)$$) is null,
            'club_id draft: the club''s admin can add to a locked starting sheet');
select t_ok(t_err($$update public.starting_sheets set tee_time = '08:10' where competition_id = '00000000-0000-0000-0000-0000000000e1'$$) is null,
            'club_id draft: the club''s admin can move a locked tee time');
select t_as('sigona_admin');
select t_ok(t_err($$update public.starting_sheets set tee_time = '08:20' where competition_id = '00000000-0000-0000-0000-0000000000e1'$$) like 'Tee time modifications are closed%',
            'club_id draft: another club''s admin can''t move it');
select set_config('request.jwt.claim.sub', '', false);

\o
\echo 'club_id_reference_clubs_test: all checks passed'
