# club_id: Course id or clubs uuid

Four tables carry a `club_id`: `player_club_memberships`, `competitions`, `club_posts` and `admin_notifications`. The app's migrations declare each one as `text references "Course"(id)`. The club portal, `club_admins` and every policy written since July 2026 key them on `clubs.id`, a uuid. Neither side has been checked against production. The evidence below says production already holds clubs uuids in at least two of the tables.

The app itself already writes clubs uuids. A handful of reads still treat `club_id` as a Course id, and they go wrong for any row that holds a clubs uuid.

Nothing here has been applied anywhere. Start with `supabase/checks/club_id_forms.sql`, which is read-only.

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
| `player_home_club` view | joins `"Course"`, so `home_club_name` is null | Draft |
| `get_user_home_club()` | joins `"Course"`, so returns "No Home Club" | Draft |
| `calculate_competition_score()` | looks up `CourseHole` by `club_id`, finds nothing, falls back to stroke index = hole number | Draft |
| `check_tee_time_lock()`, `check_tee_time_lock_insert_delete()` | lets a club through the lock only if the caller created the club's `"Course"` row, which never matches | Draft: the club's admins get through instead. Course creators no longer do |

## What production probably has

Unverified. Each point rests on a migration that compiled in production; `uuid = text` has no operator, so a policy or SQL function comparing the two fails when it's created.

- **`club_posts.club_id` is uuid.** The portal's `20260720123752_fix_club_posts_rls.sql` says it was applied to production on 2026-07-20 over MCP. Its policies compare `ca.club_id = club_posts.club_id` with no cast. Its header also says the live table was created outside both repos.
- **`competitions.club_id` is uuid**, if `20260921100000_security_hardening.sql` ran there. `can_write_competition_round` (language sql) joins `ca.club_id = c.club_id`.
- **`admin_notifications.club_id` is text**, if that same migration ran. Its policies compare `club_id in (select ca.club_id::text …)`.
- **`player_club_memberships.club_id` is uuid**, if `20261216100000_club_post_reactions.sql` ran: `can_see_club_post` compares `m.club_id = p.club_id` with `p` uuid. Otherwise it's unknown.

One consequence: the repo can't build a database from scratch. `security_hardening` fails against the repo's own text `competitions.club_id`.

## What this branch changes

- **Reciprocal play works with either column type.** A second pass of the local test builds `player_club_memberships.club_id` and `admin_notifications.club_id` as uuid. It found that `preview_reciprocal_pass` would have failed there (`uuid = text`). Every comparison now casts both sides to text, and `20261219000100` drops any `"Course"` key by looking it up in the catalog instead of by name.
- **`supabase/checks/club_id_forms.sql`**: the read-only check for production.
- **`supabase/drafts/club_id_reference_clubs.sql`**: the draft migration. It's outside `migrations/` so nothing applies it by accident. It stops if any row isn't a clubs id. For a text column it drops the `"Course"` key and adds a uuid check, a clubs trigger and delete-with-club. For a uuid column it adds a clubs key only if there is none. It also fixes the five database readers above.
- **App**: the feed names a competition's club from the membership instead of the embed. Scoring and scanning resolve the course through `clubs.course_id` (`lib/core/clubs/club_course.dart`). Both work before and after the draft, so they can ship first.
- **Local test** (`supabase/tests/run_reciprocal_play_test.sh`): runs the reciprocal tests and the draft's test against text tables and again against uuid tables. Each pass covers the guard, re-running, writes, deleting a club, the home club readers, scoring and the starting-sheet lock.

## Order

1. Run `supabase/checks/club_id_forms.sql` against production.
2. If a table holds Course ids, look at them. The draft ends with a query that repoints ids mapping to exactly one club.
3. Ship the app change. It also fixes the feed if `competitions` already references `clubs`.
4. Apply `20261219000000_reciprocal_play.sql`, `20261219000100_memberships_reference_clubs.sql`, then the draft moved into `migrations/` with a later timestamp.

Not covered: the portal (read only here), and the app's `createCompetition`, which has no caller.
