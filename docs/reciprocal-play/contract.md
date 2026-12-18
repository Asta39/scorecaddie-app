# Reciprocal play — shared contract (app + portals)

Source plan: https://claude.ai/artifact/CT1dU9ECoPmLePrpYDpx1a ("Reciprocal play: plan for the portals and app").
This file fixes the names both repos build against. The app repo owns the SQL
(`scorecaddie-app/supabase/migrations`); the portals code calls it. If you must
change a name or shape, change it here too and say so in your report.

Verify before relying on it: user ids are `text` matching `public."User".id` and
compared with `auth.uid()::text` (check `20261023000000_policies_use_auth_uid.sql`);
club ids are `clubs.id` uuid. `player_club_memberships.club_id` is `text` holding
`clubs.id` as text in practice, so compare `club_id = <uuid>::text`.

## Defaults for the plan's open questions (until Ian decides)

- The reciprocal fee excludes the caddie; `Course.caddie_fee` is charged on top at the shop.
- One pass = one round on one day. A visit is one checked-in pass. No-shows and cancellations don't count.
- `guests_allowed` only controls whether a reciprocal visitor may add guests to the booking; guests pay visitor rates at the shop.
- No plan gating: every club can use reciprocal play.
- Payment stays "at the shop" (phase 5, in-app payment, is out of scope).

## Tables (migration `20261219000000_reciprocal_play.sql`)

`reciprocal_agreements`
- `id uuid pk`, `club_a uuid → clubs`, `club_b uuid → clubs`, `check (club_a < club_b)`, `unique (club_a, club_b)`
- `status text` in `proposed | active | paused | ended`, default `proposed`
- `proposed_by_club uuid → clubs`, `proposed_by text`, `accepted_by text`, `accepted_at timestamptz`
- `starts_on date`, `ends_on date` (nullable), `distance_km numeric` (nullable), `created_at`, `updated_at`

`reciprocal_terms` — one row per direction; `host_club_id` is the club being visited
- `id uuid pk`, `agreement_id uuid → reciprocal_agreements on delete cascade`, `host_club_id uuid → clubs`, `unique (agreement_id, host_club_id)`
- `fee_kes_18 int not null default 0`, `fee_kes_9 int` (null = 9 holes not offered)
- `visits_per_period int` (null = no cap), `period text` in `month | year`, default `month`
- `eligible_types text[]` default `{full}` (values of `player_club_memberships.membership_type`)
- `blocked_weekdays smallint[]` default `{}` (ISO: 1 = Monday … 7 = Sunday)
- `certificate_required text` in `never | weekends | always`, default `never`
- `guests_allowed bool` default false, `advance_days int` default 14
- `home_approval text` in `auto | manual`, default `auto` — set by the HOME club (the club that is not `host_club_id`)
- `updated_at`

`reciprocal_offplatform_partners` — partners not on ScoreCaddie, listed only
- `id uuid pk`, `club_id uuid → clubs`, `name text`, `location text`, `notes text`, `created_at`

`reciprocal_passes`
- `id uuid pk`, `token text unique` (32+ random url-safe chars), `code text unique` (6 chars from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`)
- `player_id text`, `home_club_id uuid`, `host_club_id uuid`, `terms_id uuid → reciprocal_terms`
- `booking_id uuid → casual_tee_time_bookings` (nullable), `play_date date`, `holes smallint` in `9 | 18`, `fee_kes int`
- `status text` in `requested | approved | declined | used | expired | revoked`
- `decided_by text`, `decided_at timestamptz`, `handicap_index numeric`, `handicap_as_of timestamptz`, `created_at`
- QR payload: `scorecaddie://pass/<token>`. The code is the typed fallback.

`reciprocal_visits`
- `id uuid pk`, `pass_id uuid unique → reciprocal_passes`, `player_id text`, `home_club_id uuid`, `host_club_id uuid`
- `played_on date`, `checked_in_by text`, `rate_kes int`, `payment text` default `at_shop`, `payment_reference text`, `created_at`

`casual_tee_time_bookings` new nullable columns: `rate_type text` in `member | reciprocal | visitor | guest`, `fee_kes int`, `pass_id uuid → reciprocal_passes`.

RLS: on for all new tables. Players read their own passes and visits. Club admins read agreements, terms, passes and visits where their club is a party. Any signed-in user reads `active` agreements and their terms (the app's partner lists). No direct insert/update/delete policies: every write goes through the functions below.

## Helpers

- `reciprocal_km_between(lat1, lon1, lat2, lon2) returns numeric` — Haversine, km.
- `reciprocal_admin_club() returns uuid` — the caller's `club_admins.club_id` where `is_active`, else null. (Reuse an existing helper if one already does this.)
- `reciprocal_good_standing(p_player text, p_club uuid) returns bool` — membership `status = 'active'` and (`renewal_date` is null or `>= current_date`).

## Functions (all `security definer`, `set search_path = public`)

Player (app):
- `reciprocal_partners(p_club uuid default null) returns jsonb` — active partners of `p_club` (default: caller's home club): `[{club_id, name, location, logo_url, course_id, terms_as_visitor: {...terms}, distance_km}]`, plus off-platform partners with `on_platform: false`.
- `reciprocal_eligibility(p_host_club uuid, p_date date, p_holes int default 18) returns jsonb` —
  `{eligible, reason, fee_kes, visits_used, visits_cap, period, certificate_required, guests_allowed, home_club_id, home_club_name, terms_id}`.
  `reason` when not eligible: `no_agreement | not_member | not_good_standing | type_not_eligible | cap_reached | blocked_day | too_far_ahead | holes_not_offered`.
- `request_reciprocal_pass(p_host_club uuid, p_date date, p_holes int default 18, p_booking_id uuid default null) returns reciprocal_passes` — re-runs eligibility (raises with the reason code if not eligible), snapshots `"User"."handicapIndex"`, sets the booking's `rate_type = 'reciprocal'`, `fee_kes`, `pass_id`. `home_approval = auto` → `approved`; `manual` → `requested` plus an `admin_notifications` row for the home club.
- `my_reciprocal_passes() returns setof reciprocal_passes` (or a jsonb list with host club name/logo).

Home club admin (portal):
- `decide_reciprocal_pass(p_pass uuid, p_approve bool) returns reciprocal_passes` — caller must be the home club's admin; status `requested` only. Notifies the player.
- `set_reciprocal_home_approval(p_terms uuid, p_mode text) returns reciprocal_terms` — caller must be the non-host club's admin.

Host club admin (portal):
- `propose_reciprocal_agreement(p_partner uuid) returns reciprocal_agreements` — creates `proposed` with `distance_km` from each club's `Course` coordinates (via `clubs.course_id`), plus default terms rows for both directions. Notifies the partner's admins.
- `respond_reciprocal_agreement(p_agreement uuid, p_accept bool)` — partner side only; accept → `active`, `starts_on = current_date`; decline → `ended`.
- `set_reciprocal_agreement_status(p_agreement uuid, p_status text)` — either party; `paused | active | ended` (active only from paused).
- `upsert_reciprocal_terms(p_agreement uuid, p_terms jsonb) returns reciprocal_terms` — the caller's club is the host; every field except `home_approval`.
- `preview_reciprocal_pass(p_token_or_code text) returns jsonb` — host admin only; read-only: `{pass_id, player_name, player_photo_url, home_club_name, good_standing, membership_type, handicap_index, handicap_as_of, play_date, holes, fee_kes, visits_used, visits_cap, status, problem}` where `problem` is null or `wrong_club | wrong_date | not_approved | already_used | expired | revoked | not_good_standing`.
- `check_in_reciprocal(p_pass uuid) returns reciprocal_visits` — re-checks everything, writes the visit, sets the pass `used`.
- `reciprocal_report(p_from date, p_to date) returns jsonb` — per partner: `{partner_club_id, partner_name, visits_in, visits_out, fees_in_kes, balance}` for the caller's club.

Job:
- `expire_reciprocal_passes()` — approved/requested passes with `play_date < current_date` → `expired`; agreements past `ends_on` → `ended`. Scheduled with `pg_cron` daily (follow the pattern in the portals' `20260722020000` cron migration).

## Separate migration, NOT verified against production

`20261219000100_memberships_reference_clubs.sql` — repoint `player_club_memberships.club_id` to `clubs(id)`. Several tables were created outside the migrations, so this file must start with a comment saying it is unverified and must be checked against the live schema before it is applied.

## Demo data (same story in both demo modes)

Home club of the demo player and the demo admin: **Karen Country Club**.
- Sigona Golf Club ↔ Karen: active. Sigona hosts Karen members at KSh 1,500 (18) / KSh 900 (9), 2 visits a month, full members, Wednesdays blocked, certificate on weekends, auto approval.
- Muthaiga Golf Club ↔ Karen: active. KSh 2,500 (18), 2 a month, no 9-hole rate, manual approval by Karen.
- Limuru Country Club → Karen: proposed by Limuru, waiting for Karen.
- Off-platform: Arusha Gymkhana (Tanzania).
- One pending pass request from a Karen member to Muthaiga; a month of visits both ways with Sigona.

## Additions from the app session (2026-12-18)

Nothing above was renamed. These are additions or details the SQL settled; the
portal can rely on them.

- **Today is Nairobi's date.** `reciprocal_today()` returns `(now() at time zone 'Africa/Nairobi')::date`; every "today" check (check-in day, past dates, expiry, `starts_on`) uses it.
- **Errors.** Functions raise with the reason as the whole message (`raise exception 'cap_reached'`), so the client can match `error.message`. Codes besides the eligibility reasons: `not_signed_in`, `not_allowed` (errcode 42501), `booking_not_found`, `booking_mismatch` (booking date or course differs from the pass), `booking_has_pass`, `not_requested`, `invalid_mode`, `invalid_status`, `invalid_transition`, `invalid_partner`, `agreement_exists`, `not_proposed`, `agreement_ended`, `pass_not_found`, `name_required`, `not_cancellable`.
- **`reciprocal_eligibility`**: new reason `past_date`. Order of checks: `not_member`, `no_agreement`, `not_good_standing`, `type_not_eligible`, `cap_reached`, `blocked_day`, `past_date`, `too_far_ahead`, `holes_not_offered`. When an agreement is found the terms come back even if not eligible. Extra keys: `fee_kes_18`, `fee_kes_9`, `blocked_weekdays`, `advance_days`, `home_approval`. `p_date` may be null (date checks skipped).
- **Cap counting.** `visits_used` counts checked-in visits plus live passes (`requested`, `approved`) whose play date falls in the period, so a player can't hold more passes than the cap. Check-in re-checks against checked-in visits only.
- **`reciprocal_partners`** rows also carry `on_platform: true` and `agreement_id`; off-platform rows carry `id`, `notes` and `club_id: null`.
- **`my_reciprocal_passes()`** returns a jsonb list: every pass column plus `host_club_name`, `host_logo_url`, `host_course_id`, `home_club_name`, `tee_time` (from the booking), `qr_payload`.
- **New player function `cancel_reciprocal_pass(p_pass uuid) returns reciprocal_passes`**: the player's own `requested`/`approved` pass → `revoked` (so a cancelled booking stops counting against the cap). Raises `not_cancellable` otherwise. The app calls it when a tee time with a pass is cancelled.
- **`decide_reciprocal_pass`** with `false` also takes the reciprocal rate off the linked booking (`rate_type = 'visitor'`, `fee_kes` and `pass_id` null). The player is notified in `"Notification"` with `dataJson` `{type: 'reciprocalPass', pass_id, status}`.
- **Admin notifications** use `admin_notifications.club_id = <clubs.id>::text`, with links `/reciprocal?pass=<id>` and `/reciprocal?agreement=<id>`.
- **`propose_reciprocal_agreement`** on a pair whose agreement is `ended` reuses that row (the pair is unique) and resets it to `proposed`. Coordinates are `"Course".latitude` / `longitude`.
- **`respond_reciprocal_agreement`** returns the agreement. Decline sets `ended` with `ends_on = today`.
- **`set_reciprocal_agreement_status(..., 'ended')`** sets `ends_on = today` and revokes `requested`/`approved` passes for later days.
- **`preview_reciprocal_pass`** accepts the token, the full `scorecaddie://pass/<token>` payload, or the code in any case. Unknown → raises `pass_not_found`. Another club's pass → only `{pass_id: null, problem: 'wrong_club'}`, no player details. Extra key `code`. Problem order: `revoked`, `already_used`, `expired` (status or past date), `not_approved`, `wrong_date`, `not_good_standing`. `visits_used` here counts checked-in visits in the period.
- **`reciprocal_report`** rows also carry `fees_out_kes`; `balance = visits_in - visits_out` (positive: the caller's club hosted more). Partners are every agreement in any status plus any club with visits in either direction.
- **Off-platform partners** are written through two new functions (the table has no write policies): `upsert_reciprocal_offplatform_partner(p_id uuid, p_name text, p_location text default null, p_notes text default null) returns reciprocal_offplatform_partners` (null `p_id` creates; the caller's club owns it) and `delete_reciprocal_offplatform_partner(p_id uuid)`.
- **`expire_reciprocal_passes()`** returns `{passes_expired, agreements_ended}`; scheduled as `reciprocal-expire-passes` at `15 21 * * *` UTC (00:15 Nairobi). The migration skips scheduling where `pg_cron` isn't installed.
- **`20261219000100_memberships_reference_clubs.sql`** keeps `club_id` as text (so every `club_id = <uuid>::text` comparison keeps working) and enforces the reference with a uuid check constraint, an insert/update trigger and an on-delete trigger on `clubs`, instead of a foreign key (which would need the column to become uuid). It stops with an error if any row holds a non-clubs id.
- **Club notices** go to `admin_notifications` keyed on the clubs uuid, which is what the portal and the security_hardening policy read. The table was first created with `club_id` referencing `"Course"(id)`, and production is unverified: if that reference rejects the uuid, the notice falls back to the club's `course_id`, and if that fails too it is skipped. A notice never fails a pass or an agreement change. Before go-live, check which form production's `admin_notifications`, `competitions` and `club_posts` use; the portal writes clubs uuids into all three.
- **Either column type.** Production may hold `player_club_memberships.club_id` and `admin_notifications.club_id` as uuid rather than the repo's text, so both migrations compare `club_id::text` with `<uuid>::text` and never rely on the column's type. See `docs/club-id-reconcile.md`.
- **Local test.** `supabase/tests/run_reciprocal_play_test.sh` runs both migrations on a throwaway Homebrew Postgres (port 54329) with stubs, once with those columns as text and once as uuid.
