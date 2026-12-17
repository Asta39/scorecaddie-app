-- Checks 20261219000100_memberships_reference_clubs.sql on the throwaway
-- database left by reciprocal_play_test.sql (run_reciprocal_play_test.sh).

\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
\set migration `cat supabase/migrations/20261219000100_memberships_reference_clubs.sql`

-- 1. A membership holding a Course id stops the migration and changes nothing.
insert into public.player_club_memberships (player_id, club_id)
  values ((select id from public."User" where name = 'Nobody'), 'karen-cc');
select public.t_ok(public.t_err(:'migration') like 'player_club_memberships has club_id values that are not clubs ids%',
                   'memberships: a Course id in club_id stops the migration');
select public.t_ok(not exists (select 1 from pg_constraint where conname = 'player_club_memberships_club_id_is_uuid'),
                   'memberships: nothing applied');
delete from public.player_club_memberships where club_id = 'karen-cc';

-- 2. With clean data it applies, and then holds the line.
select public.t_ok(public.t_err(:'migration') is null, 'memberships: applies on clean data');
select public.t_ok(public.t_err($$insert into public.player_club_memberships (player_id, club_id)
                                  values ((select id from public."User" where name = 'Nobody'), 'karen-cc')$$)
                   like 'invalid input syntax for type uuid%', 'memberships: a Course id is refused');
select public.t_ok(public.t_err($$insert into public.player_club_memberships (player_id, club_id)
                                  values ((select id from public."User" where name = 'Nobody'), gen_random_uuid()::text)$$)
                   like '%is not a clubs id', 'memberships: an unknown club is refused');
select public.t_ok(public.t_err($$insert into public.player_club_memberships (player_id, club_id)
                                  values ((select id from public."User" where name = 'Nobody'),
                                          (select id::text from public.clubs where name = 'Limuru Country Club'))$$)
                   is null, 'memberships: a real club is accepted');
delete from public.reciprocal_offplatform_partners;
delete from public.clubs where name = 'Nyali Golf & Country Club';
select public.t_ok(not exists (select 1 from public.player_club_memberships m
                               join public."User" u on u.id = m.player_id where u.name = 'Achieng'),
                   'memberships: deleting a club removes its memberships');
select public.t_ok(public.t_err(:'migration') is null, 'memberships: safe to re-run');

\o
\echo 'memberships_reference_clubs_test: all checks passed'
