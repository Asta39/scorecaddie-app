# ScoreCaddie player app: screen review

Captured 15 Dec 2026 on an iPhone 17 simulator (iOS 26.5) in demo mode, signed in as a player with demo data on the phone only. Screenshots are in `design/screenshots/` (1206×2622, status bar set to 9:41). Coach and caddie screens are still to come.

Checked against the Apple-inspired fundamentals and phone skills (the ones Folio uses).

## What's working

- **The design system holds together.** It uses one quiet grey canvas, white grouped cards, one green accent, a large-title header on every screen and a floating tab bar. The type scale is consistent and colour is mostly kept for meaning.
- **Five tabs (Today, Play, Stats, Club, You)** with single-word labels, matching the phone skill's 3–5 rule.
- **The top job is close to hand.** From launch, Today → Start round → course → Tee off takes four taps, and the scoring screen keeps − / + and Next hole within thumb reach.
- **Some screens explain themselves well.** Round setup shows your course handicap ("13 shots") before you tee off. The Handicap record sheet shows exactly which 8 of 20 differentials count, and the copy is plain and warm.
- **Delight is there.** The achievement figures (73-achievements) and the bag screen are the strongest screens in the app and the best candidates for mockups.

## Bugs found (code-confirmed)

| # | Where | What's wrong | Code |
|---|---|---|---|
| B1 | Stats → strokes-vs-par chart | The points are drawn with the best score at the top, but the axis labels put the highest score there. Your best round (+11) sits on the "+27" line. | `lib/screens/analytics/analytics_screen.dart:315` vs `:318` |
| B2 | Stats → "Best N of your last N differentials" | It reads `recentRoundsProvider`, which is limited to 5 rounds, so a golfer with 20 rounds sees "Best 4 of your last 5". The green chips average 12.5 while the index says 12.8. The Handicap record sheet gets this right. | `analytics_screen.dart:172`, `stats_providers.dart:109` |
| B3 | Leaderboard | The first fetch is debounced by 5 s, so every open and every tab switch shows a spinner for at least 5 s before anything is requested. | `lib/core/services/leaderboard_service.dart:114,130` |
| B4 | Handicap record → "Exceptional score or cap?" | Rounding (12.75 → 12.8) passes the `>= .05` test, so it says **Yes** when nothing was applied. | `lib/screens/profile/profile_screen.dart:1595` |
| B5 | Range session page | The title shows the raw enum: "FREE session". | `lib/screens/practice/session_summary_screen.dart:229` |
| B6 | Round setup sheet | When the keyboard opens for the marker's name, the sheet overflows by 189 px and the yellow/black debug stripe shows. In release builds it clips instead. | screenshot `issues/round-setup-keyboard-overflow.png` |
| B7 | Handicap engine (from earlier) | A new golfer's low index starts at the server default of 0.0, so the +5.0 hard cap holds their index at 5.0. | `lib/core/utils/whs_engine.dart` (anchor) |

## Design findings (against the skills)

**Familiarity / Simplicity**
1. **Play opens to a menu, not content** (20-play). The phone checklist says "each destination opens to its hero content, not a menu". Play could lead with the course list (the "Where are you playing?" screen), with tee times and range as secondary rows.
2. **"Home club" and "club membership" are two concepts with one name.** You shows *Home club: Karen Country Club*, while Club says "No club yet". Competitions shows the Karen crest next to "Join a club". Booking says Karen "isn't your home club". Pick one model and name it.
3. **Two routes to Settings on You**: the gear button and the Settings row.
4. **Restaurant row → "Clubhouse" page title.** The label doesn't match the page it opens.
5. **Competitions copy says "Pick your home club under Profile, Clubs"**, but there is no Profile tab (it's *You*) and the row is called *My clubs*.

**Empty, loading and error states** (the checklist wants these designed, not defaulted)
6. **The mascot empty-state card is misaligned** wherever it's used (32, 60, 74). The mascot sits bottom-left, the text floats off to the right with a large gap, and the button is left-aligned under it.
7. **Empty states disagree in form.** Feed uses plain grey text, Events a white pill, Restaurant a chat bubble with no action. The no-club Club tab puts "Join a club" at the very bottom, under "Your other clubs".
8. **Loading uses bare spinners** (55) where the skill asks for skeletons of the real layout. Pro avatars load as blank grey circles with no initials fallback (58).
9. **Error copy sounds broken.** When AI analysis fails, the range session shows "Session analysis unavailable, but the numbers don't lie…". Better to hide the section or say what to do.

**Responsibility (trust)**
10. **Ratings with no reviews.** Pros show "★ 5.0 · 0 reviews". Show "New" until there are reviews.
11. **The national leaderboard mixes 9-hole and 18-hole rounds and keeps junk scores.** A gross "3" is #1 in Kenya, and 39 and 40 rank above a real 75 (56).
12. **Notification permission is asked at launch with no context** (from the onboarding capture), and after a refusal an "Open Settings" alert appears on every launch. The skill says to ask in context, at the moment it's needed, with a reason (for example the "Remind me 30 minutes before" toggle when booking).

**Craft**
13. **Course page:** "Longest 66…" is truncated (6,605 yd doesn't fit). Every tee shows rating 72.0 / slope 113, the placeholder values, which makes course handicap and differentials approximate. The scoring header shows "SI –" (stroke index missing).
14. **Today:** "Rounds this week 0" sits right above "Weekly streak … You've played this week".
15. **Round history:** "+18" is red and "+15" is blue, with no visible rule for the colour.
16. **Marker's name field has autocorrect on**, so "Otieno" became "can". Name fields should turn autocorrect off.
17. **Names aren't normalised**: "watson" lowercase on You and in booking but "Watson" on Today, and "DOUGLAS NDERITU" in all caps.
18. **Sign-in:** the Terms/Privacy line is clipped by the bottom fade.
19. **Settings:** the "My clubs" label wraps onto two lines because the value text is too long.
20. **Practice stats bar chart** has no session labels on the x-axis.

**Fixed during this pass:** opening a coach's profile counted a real profile view on the server, even in demo mode. `incrementViews` now skips in demo mode (`lib/core/cloud/api_service.dart:112`). One view was already recorded on Sace's profile before the fix.

## Not reviewable as this player

These screens need server data the demo player doesn't have. Club feed, events, members, competitions, the restaurant menu, results and a booked tee time all need a club membership, and the friends leaderboard needs friends. Real other users appear on the Kenya leaderboard and in Caddies & coaches. Those captures are for review only, **not for mockups**, and neither is the Settings screen, which shows the account's real email.

## Best screens for mockups

`10-today`, `12-round-detail`, `25-scoring-hole`, `23-round-setup`, `40-stats` (after B1 is fixed), `71-handicap-record`, `72-my-bag`, `73-achievements`, `33-range`, `35-practice-stats`.

---

# Coach app (demo coach)

Captured from a made-up coach, "Amani Odhiambo" at Karen Country Club, built with `--dart-define=DEMO_MODE=true --dart-define=DEMO_ROLE=coach`. The signed-in account shows as this coach on the phone only. Its stored role, name and server profile are unchanged. Sessions, students, drills, payments and notes come from `lib/core/demo/demo_coaching.dart`, and every write (record payment, attendance, notes, new session, new drill) stays in memory. All student names are invented, so every coach capture is safe for mockups.

Screens: `80-coach-today`, `81-coach-today-scrolled`, `82-coach-sessions`, `83-coach-session-detail`, `84-coach-students`, `85-coach-student-detail`, `86-coach-drills`, `87-coach-drills-sent`, `88-coach-money`, `89-coach-money-by-session`, `90-coach-drill-edit`.

## Why coach sign-up locked the app (fixed)

- **C1. No camera permission text.** `ios/Runner/Info.plist` had no `NSCameraUsageDescription`. iOS kills any app that opens the camera without it, and the coach photo step opens the camera directly. The scorecard scanner would crash the same way. Added the camera, photo library and location texts. Location was missing too, so GPS distances could never get permission on iOS.
- **C2. Camera-only photo step with no way past it.** The photo step only offered the camera, had no error handling, and can't be passed without a photo. With no camera (simulator) or access refused, people were stuck. It now offers "Take photo" or "Choose from photos" and explains a failure.
- **C3. Camera permission always denied on iOS.** `permission_handler` compiles each iOS permission out unless the Podfile switches it on, so friend-code and course QR scanning always said "needs the camera". Added `PERMISSION_CAMERA=1` in `ios/Podfile`.

Not verified in the app: reaching the onboarding photo step needs a fresh account. The changes are built, analysed and tested, but the photo sheet hasn't been tapped through on a phone.

## Coach design findings

1. **"New students" isn't newest first.** The dashboard takes the first three enrollments as returned (`coach_dashboard_screen.dart:166`), so a student from three weeks ago shows as new. Sort by `enrolled_at` descending.
2. **"KES · KES 9,600 still owed"** on Money repeats the currency, and the whole line is red. Try "KES · 9,600 still owed", with only the amount in the warning colour.
3. **"Taking bookings" defaults to off**, with the subtitle "Hidden from new bookings", for a coach with full sessions. If off really is the default for new coaches, ask about it during onboarding; otherwise players can't find them.
4. **Notification nag on every launch.** The "Open Settings / notifications turned off" alert shows at each cold start once notifications are refused. Ask once, then leave it to Settings.
5. **Pushed screens put a large bold title next to the back button** ("Sessions", "Students") above an even larger page title. Two headings compete; the back label should be the quiet one.
6. **Student list subtitles wrap** to two lines ("Junior academy · Ladies' / beginners"). Show the session count, or the first session plus "+1".

## Best coach screens for mockups

`80-coach-today`, `83-coach-session-detail`, `85-coach-student-detail`, `88-coach-money`, `86-coach-drills`.
