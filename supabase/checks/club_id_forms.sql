-- Which form does each club_id hold in production? READ ONLY: it changes nothing.
--
-- Two plain select queries, no transaction, so it also runs in a read-only
-- session. Run each on its own in the Supabase SQL editor (it shows only the
-- last result), or both with psql. It reads the four tables whose club_id the app
-- migrations declare as "Course"(id) and the portal writes as clubs(id).
--
-- How to read query 1:
--   column    the club_id type and any foreign key on it. "uuid -> clubs(id)"
--             means the table is already on clubs ids; "text -> "Course"(id)"
--             means the Course reference is still enforced.
--   values    how many rows hold a clubs id, a Course id that maps to exactly
--             one club through clubs.course_id, a Course id with no club, or
--             something else. Only "clubs ids" is safe for
--             supabase/migrations/20261218235900_club_id_reference_clubs.sql.
--   sample    up to five values that are not clubs ids, with the club each
--             would map to.
--   function  whether the function or view still reads "Course", or (for
--             scoring) looks the holes up by club_id without going through
--             clubs.course_id.
--   policy    the row-level policies on the four tables (their comparisons
--             show what type each side has).
-- Query 2 lists which of the related app migrations production has recorded,
-- matched by name: production records some under a different timestamp
-- (security_hardening is 20260921153418 there). Migrations applied by hand
-- in the dashboard are not recorded, so a missing row proves nothing.

-- Query 1
with ids as (
  select 'player_club_memberships' as t, club_id::text as v from public.player_club_memberships
  union all select 'competitions', club_id::text from public.competitions
  union all select 'club_posts', club_id::text from public.club_posts
  union all select 'admin_notifications', club_id::text from public.admin_notifications
),
kinds as (
  select i.t, i.v,
         case
           when exists (select 1 from public.clubs c where c.id::text = i.v) then 'club'
           when exists (select 1 from public."Course" co where co.id = i.v)
                and (select count(*) from public.clubs c where c.course_id = i.v) = 1 then 'course_mapped'
           when exists (select 1 from public."Course" co where co.id = i.v) then 'course_unmapped'
           else 'other'
         end as k,
         (select c.name from public.clubs c where c.course_id = i.v limit 1) as maps_to
  from ids i
),
report as (
  select 1 as ord, 'column' as section, c.table_name::text as item,
         c.data_type || coalesce(' -> ' || (
           select string_agg(k.conname || ': ' || pg_get_constraintdef(k.oid), '; ')
           from pg_constraint k
           where k.conrelid = format('public.%I', c.table_name)::regclass
             and k.contype in ('f', 'c')
             and pg_get_constraintdef(k.oid) ilike '%club_id%'
         ), ' (no foreign key or check)') as detail
  from information_schema.columns c
  where c.table_schema = 'public' and c.column_name = 'club_id'
    and c.table_name in ('player_club_memberships', 'competitions', 'club_posts', 'admin_notifications')

  union all
  select 2, 'values', t,
         format('%s rows: %s clubs ids, %s Course ids that map to one club, %s Course ids with no club or several, %s other',
                count(*), count(*) filter (where k = 'club'), count(*) filter (where k = 'course_mapped'),
                count(*) filter (where k = 'course_unmapped'), count(*) filter (where k = 'other'))
  from kinds group by t

  union all
  select 3, 'sample', t,
         array_to_string((array_agg(distinct v || ' -> ' || coalesce(maps_to, 'no club')))[1:5], ', ')
  from kinds where k <> 'club' group by t

  union all
  select 4, 'function', p.oid::regprocedure::text,
         case when pg_get_functiondef(p.oid) ~ '"Course"' then 'reads "Course"'
              when pg_get_functiondef(p.oid) ~ '"courseId" = v_club_id'
                   and pg_get_functiondef(p.oid) !~ 'course_id' then 'looks up "CourseHole" by club_id'
              else 'does not read "Course"' end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in ('get_user_home_club', 'check_tee_time_lock', 'check_tee_time_lock_insert_delete',
                      'calculate_competition_score', 'can_write_competition_round', 'can_see_club_post',
                      'reciprocal_notify_club')

  union all
  select 4, 'function', 'view player_home_club',
         case when pg_get_viewdef(to_regclass('public.player_home_club')) ~ 'Course' then 'reads "Course"'
              when to_regclass('public.player_home_club') is null then 'missing'
              else 'does not read "Course"' end

  union all
  select 5, 'policy', tablename || '.' || policyname,
         coalesce('using: ' || qual, '') || coalesce('  check: ' || with_check, '')
  from pg_policies
  where schemaname = 'public'
    and tablename in ('player_club_memberships', 'competitions', 'club_posts', 'admin_notifications')
)
select section, item, detail from report order by ord, item;

-- Query 2 (if supabase_migrations does not exist, the CLI never applied anything; skip it)
select e.name, string_agg(m.version, ', ' order by m.version) as recorded_as
from (values
  ('player_club_memberships'), ('formal_competitions'), ('club_posts'),
  ('notification_webhooks'), ('security_hardening'), ('club_post_reactions'),
  ('reciprocal_play'), ('memberships_reference_clubs'), ('club_id_reference_clubs')
) as e(name)
left join supabase_migrations.schema_migrations m on m.name ilike '%' || e.name || '%'
group by e.name
order by min(m.version) nulls last, e.name;
