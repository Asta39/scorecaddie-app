# club_id: Course id or clubs uuid

Four tables carry a `club_id`: `player_club_memberships`, `competitions`, `club_posts` and `admin_notifications`. The app's migrations declare each one as `text references "Course"(id)`. The club portal, `club_admins` and every policy written since July 2026 key them on `clubs.id`, a uuid. Production follows the portal for three of the four tables (see below).

The app itself already writes clubs uuids. A handful of reads still treat `club_id` as a Course id, and they go wrong for any row that holds a clubs uuid.

Applied to production on 2026-12-18: `supabase/migrations/20261218235900_club_id_reference_clubs.sql`, then `20261219000000_reciprocal_play.sql`, in one transaction (see "Applied" below).

## Who writes which form

| Writer | Table | Form |
|---|---|---|
| App: `memberships_screen.dart`, `overview_tab.dart`, `onboarding_flow_screen.dart` | memberships | clubs uuid (ids come from `clubs` and `match_user_to_clubs`) |
| App: `CompetitionActions.createCompetition` | competitions | whatever the caller passes; nothing in the app calls it |
| Portal: competitions pages | competitions | clubs uuid (from `club_admins`) |
| Portal: news page | club_posts | clubs uuid |
| DB: `trigger_underpaid_admin_notification` | admin_notifications | copies `competitions.club_id` |
| DB: `reciprocal_notify_club` | admin_notifications | clubs uuid, falling back to the club's course id if a Course reference refuses it |

## Who reads which form

These expect a clubs uuid, and work:
- the app's club feed and members list, which filter by the membership's `club_id`;
- `userClubMembershipsProvider`, which names clubs from `clubs`;
- `playerHomeClubIdProvider`, which filters competitions by the home club's `club_id`;
- the portal's competitions, news and notification bell;
- `can_see_club_post`, `can_write_competition_round`, the `admin_notifications` policies and the portal's `club_posts` policies;
- reciprocal play;
- the `initiate-competition-payment` and `paystack-webhook` edge functions, which compare `competitions.club_id` with `player_club_memberships.club_id` (same form on both sides).

These expect a Course id, and go wrong when the row holds a clubs uuid:

| Reader | What goes wrong | Fix |
|---|---|---|
| `club_feed_provider.dart`, both feeds: `Course:club_id(name)` | PostgREST needs a foreign key to embed through. If `competitions.club_id` references `clubs`, the whole query fails and the feed shows nothing | App change on this branch |
| `competition_providers.dart`, certifying a scanned round | files the round under the club uuid as its `courseId`; the course name falls back to the competition name | App change on this branch |
| `competition_scan_submit_screen.dart` | looks up `CourseHole` and `Course` by the club uuid, finds nothing, and the scan gets no par or stroke index | App change on this branch |
| `player_home_club` view | joins `"Course"`, so `home_club_name` is null | Migration 20261218235900 |
| `get_user_home_club()` | joins `"Course"`, so returns "No Home Club" | Migration 20261218235900 |
| `calculate_competition_score()` | looks up `CourseHole` by `club_id`, finds nothing, falls back to stroke index = hole number | Migration 20261218235900 |
| `check_tee_time_lock()`, `check_tee_time_lock_insert_delete()` | lets a club through the lock only if the caller created the club's `"Course"` row, which never matches | Migration 20261218235900: the club's admins get through instead. Course creators no longer do |

## What production has

Checked read-only on 2026-12-18 with `supabase/checks/club_id_forms.sql`, run by the portal session for Ian:

- `competitions`, `club_posts` and `player_club_memberships`: uuid, with a foreign key to `clubs(id)`. Every row holds a clubs id (6, 1 and 8 rows).
- `admin_notifications`: text, with a foreign key to `"Course"(id)` on delete cascade, and no rows. Its policies compare it with `club_admins.club_id::text`. So today a notice written with a clubs id is rejected, and one written with a Course id is never shown to an admin. With reciprocal play applied alone, club notices fall back to the course id and nobody sees them.
- `get_user_home_club()` still joins `"Course"`, so it returns "No Home Club". `player_home_club`, `can_see_club_post` and `can_write_competition_round` don't read `"Course"`: production's versions differ from the repo's.
- `calculate_competition_score()` doesn't read `"Course"`, but that run of the check couldn't tell whether it still looks up `"CourseHole"` by `club_id`. The check now reports that, and the migration replaced the function only if it does.
- The tee-time lock functions weren't reported, so they may not exist there. The migration replaces them only where they exist and still read `"Course"`.
- No `reciprocal_*` tables or functions. `20261219000000_reciprocal_play.sql` (as of 95353f9) applied cleanly inside a rolled-back transaction.
- Production records 14 migrations, the latest `20260929074514` club_mascot. Some carry different timestamps from the repo: security_hardening is `20260921153418` there. The repo can't build a database from scratch either, because security_hardening fails against the repo's own text `competitions.club_id`. So `supabase db push` is not a safe way to apply any of this.
- `20261219000100_memberships_reference_clubs.sql` isn't needed there, since memberships already reference clubs. It is harmless if applied.

## What this branch changes

- **Reciprocal play works with either column type.** A second pass of the local test builds `player_club_memberships.club_id` and `admin_notifications.club_id` as uuid. It found that `preview_reciprocal_pass` would have failed there (`uuid = text`). Every comparison now casts both sides to text, and `20261219000100` drops any `"Course"` key by looking it up in the catalog instead of by name.
- **`supabase/checks/club_id_forms.sql`**: the read-only check for production.
- **`supabase/migrations/20261218235900_club_id_reference_clubs.sql`**: the migration (written as a draft, applied by hand, then given this version). On production it:
  - repointed `admin_notifications` at clubs, keeping the column text because its policies compare text, with a uuid check, a clubs trigger and delete-with-club;
  - replaced `get_user_home_club()`;
  - left everything else alone.

  Each other reader is replaced only where its live definition still reads `"Course"` (or, for scoring, looks the holes up by `club_id`). Tables that are missing, or already reference clubs, are skipped. It stops if any row isn't a clubs id, and it is safe to run again.
- **App**: the feed names a competition's club from the membership instead of the embed. Scoring and scanning resolve the course through `clubs.course_id` (`lib/core/clubs/club_course.dart`). Both work with either schema, so they can ship first.
- **Local test** (`supabase/tests/run_reciprocal_play_test.sh`): runs the reciprocal tests and the club_id migration's test twice. First against the repo's text tables. Then against production's layout, applying the club_id migration before reciprocal play and running the check read-only. Each pass covers the guard, re-running, writes, deleting a club, the home club readers, leaving an up-to-date reader alone, scoring and the starting-sheet lock.

## Applied

On 2026-12-18, with Ian's approval, the portal session applied the club_id migration (as of e3cf177), then `20261219000000_reciprocal_play.sql` (as of 95353f9), to production over MCP in one transaction, after a clean rolled-back trial. Without comments and blank lines, that is the same SQL as `supabase/apply/20261218_notices_then_reciprocal_play.sql`. Checked live afterwards with `supabase/checks/club_id_forms.sql`:
- `admin_notifications` has the uuid check and the clubs trigger, and no `"Course"` key;
- `get_user_home_club()` no longer reads `"Course"`;
- the 5 `reciprocal_*` tables, 29 functions, 3 booking columns and the `reciprocal-expire-passes` cron job (`15 21 * * *`) exist;
- competitions (6) and memberships (8) are unchanged.
- no reader reads `"Course"` any more, and scoring wasn't flagged as looking the holes up by `club_id`, so production's own `calculate_competition_score` was left as it was.

`schema_migrations` there records `20261219000000` but not `20261218235900`, because it ran as a draft. The file is safe to run again. Either insert its row by hand, or let it run once more.

`20261219000100` was not applied, and isn't needed there. Production has only what those two commits held: change either file now and the change has to be applied separately.

Still to do: ship the app change. It fixes the club feed, which fails while `competitions` references `clubs`.

Not covered: the portal (read only here), and the app's `createCompetition`, which has no caller.
