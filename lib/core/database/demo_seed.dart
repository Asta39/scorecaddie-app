import 'dart:math';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../utils/whs_engine.dart';
import 'database.dart';

/// Sample data for screenshots and mockups (demo mode only, see
/// [AppConfig.demoMode]). Fills the local database for [uid] with a season of
/// rounds on real Kenyan courses, a full bag and some range sessions.
///
/// Everything lives on the phone: demo mode stops every push to Supabase, and
/// the rows are also marked synced. Seeded rounds carry [demoSyncId] in
/// `syncId`, so a second run is a no-op and they are easy to find and remove.
const demoSyncId = 'demo-seed';

/// Bumped when the seeded season changes: rounds from an older seed are
/// replaced (on the phone only) the next time the demo build starts.
const _seasonVersion = 'v3';

/// The demo season's score differentials, oldest first: 20 weekly rounds
/// improving from about 17 to about 12, written out rather than random so
/// the story holds together. Every index after the third round is higher
/// than the last one, so the latest index is both the WHS Low Index and the
/// lowest the player has had: Today's "Low", the chart under it and the
/// handicap page's "Your lowest yet" agree.
const demoSeason = <double>[17, 20, 16, 18, 15, 17, 19, 14, 16, 15, 13, 17, 13, 12, 15, 13, 11, 14, 12, 10];

///
/// [prepare] runs once, just before seeding (not on later launches): the app
/// passes the official course download there, a read-only pull, so rounds
/// are scored against real course and slope ratings, not the seed estimates.

/// The made-up name the demo player shows (`--dart-define=DEMO_ROLE=player`).
const demoPlayerName = 'Njeri Wambugu';

/// When the demo account shows as joined: two weeks before the season's
/// first round (about 19 weeks back), so You's "Joined" month comes before
/// the rounds it counts. The real account's own sign-up date is untouched.
DateTime demoJoinedAt(DateTime now) =>
    DateTime(now.year, now.month, now.day).subtract(Duration(days: 2 + (demoSeason.length - 1) * 7 + 2 + 14));

Future<void> seedDemoData(AppDatabase db, String uid, {Future<void> Function()? prepare}) async {
  if (!AppConfig.demoMode) return;

  final already = await (db.select(db.rounds)
        ..where((r) => r.userId.equals(uid) & r.syncId.like('$demoSyncId%')))
      .get();
  final rng = Random(41); // fixed seed: the same "season" every time
  final now = DateTime.now();
  final stale = [for (final r in already) if (!(r.syncId ?? '').startsWith('$demoSyncId-$_seasonVersion-')) r.id];
  if (already.isNotEmpty && stale.isEmpty) {
    // Rounds were seeded by an earlier build: still add any bag, range
    // sessions or notes it didn't have yet.
    await _seedBagRangeAndNotes(db, uid, now, rng);
    return;
  }
  if (stale.isNotEmpty) {
    // An older season: replace it. Demo rows only, never pushed anywhere.
    await (db.delete(db.holeScores)..where((h) => h.roundId.isIn(stale))).go();
    await (db.delete(db.rounds)..where((r) => r.id.isIn(stale))).go();
  }
  if (prepare != null) await prepare();

  // ── Courses: home club first, then two away days ────────────────────────
  final courses = <_DemoCourse>[];
  for (final name in ['Karen Country Club', 'Muthaiga Golf Club', 'Royal Nairobi Golf Club']) {
    final course = await (db.select(db.courses)..where((c) => c.name.equals(name))).getSingleOrNull();
    if (course == null) continue;
    final tees = await db.getTeesForCourse(course.id);
    final tee = tees.where((t) => t.gender == 'male').firstOrNull ?? tees.firstOrNull;
    if (tee == null) continue;
    final holes = await db.getHolesForCourse(course.id, teeId: tee.id);
    if (holes.length < 18) continue;
    courses.add(_DemoCourse(course, tee, holes.take(18).toList()));
  }
  if (courses.isEmpty) {
    debugPrint('DEMO: no seeded courses with 18 holes; skipping demo data');
    return;
  }
  final home = courses.first;

  // ── 20 rounds over five months, improving from ~17 to ~12 ──────────────
  final roundCount = demoSeason.length;
  final diffs = <double>[];
  double? index;
  double? lowest; // the season's Low Index, for the WHS caps
  for (var i = 0; i < roundCount; i++) {
    // Mostly the home course, an away day every fourth round.
    final c = (i % 4 == 3 && courses.length > 1) ? courses[1 + (i ~/ 4) % (courses.length - 1)] : home;
    final daysAgo = 2 + (roundCount - 1 - i) * 7 + rng.nextInt(3);
    final playedAt = DateTime(now.year, now.month, now.day, 7, 10 + rng.nextInt(40))
        .subtract(Duration(days: daysAgo));

    final par = c.holes.fold<int>(0, (s, h) => s + h.par);
    // The adjusted gross that gives this round's differential on these tees.
    final targetGross = (c.tee.courseRating + demoSeason[i] * c.tee.slopeRating / 113).round();
    final courseHandicap = WHSEngine.calculateCourseHandicap(
      handicapIndex: index ?? 18,
      slopeRating: c.tee.slopeRating,
      courseRating: c.tee.courseRating,
      par: par,
    );

    var total = 0, adjusted = 0, front = 0, back = 0;
    final holeRows = <HoleScoresCompanion>[];
    // Spread the strokes over par across the 18 holes, harder holes (low
    // stroke index) taking more of them, then make the total exact.
    final overByHole = _spreadOverPar((targetGross - par).toDouble(), c.holes, rng);
    final caps = [
      for (final hole in c.holes) WHSEngine.calculateESCCap(hole.par, courseHandicap, hole.handicapIndex ?? hole.holeNumber),
    ];
    final scores = fitToAdjustedGross(
      [for (var h = 0; h < 18; h++) max(c.holes[h].par - 1, c.holes[h].par + overByHole[h])],
      pars: [for (final hole in c.holes) hole.par],
      caps: caps,
      strokeIndexes: [for (final hole in c.holes) hole.handicapIndex ?? hole.holeNumber],
      target: targetGross,
    );
    for (var h = 0; h < 18; h++) {
      final hole = c.holes[h];
      final score = scores[h];
      final putts = score <= hole.par - 1 ? 1 : (rng.nextDouble() < .22 ? 3 : (rng.nextDouble() < .12 ? 1 : 2));
      final gir = score - putts <= hole.par - 2;
      final fairway = hole.par == 3
          ? null
          : (rng.nextDouble() < .52 ? 'Hit' : (rng.nextBool() ? 'Left' : 'Right'));
      final penalties = overByHole[h] >= 3 && rng.nextDouble() < .5 ? 1 : 0;

      total += score;
      if (hole.holeNumber <= 9) {
        front += score;
      } else {
        back += score;
      }
      adjusted += min(score, caps[h]);
      holeRows.add(HoleScoresCompanion.insert(
        roundId: 0, // set below
        holeNumber: hole.holeNumber,
        par: hole.par,
        score: score,
        yardage: drift.Value(hole.distance),
        putts: drift.Value(putts),
        fairwayHit: drift.Value(fairway),
        penalties: drift.Value(penalties),
        gir: drift.Value(gir),
        isSynced: const drift.Value(true),
      ));
    }

    final diff = WHSEngine.calculateScoreDifferential(
      adjustedGrossScore: adjusted,
      courseRating: c.tee.courseRating,
      slopeRating: c.tee.slopeRating,
    );
    final before = index;
    diffs.add(diff);
    index = WHSEngine.calculateHandicapIndex(diffs);
    // WHS keeps a Low Index only from 20 scores on (Rule 5.7).
    if (index != null && diffs.length >= 20 && (lowest == null || index < lowest)) lowest = index;

    final roundId = await db.into(db.rounds).insert(RoundsCompanion.insert(
      userId: drift.Value(uid),
      courseId: c.course.id,
      teeId: drift.Value(c.tee.id),
      courseName: drift.Value(c.course.name),
      tee: drift.Value(c.tee.name),
      holesPlayed: const drift.Value(18),
      totalScore: total,
      adjustedGrossScore: drift.Value(adjusted),
      totalNet: drift.Value(total - courseHandicap),
      coursePar: par,
      scoreVsPar: total - par,
      scoreDifferential: drift.Value(diff),
      handicapBefore: drift.Value(before),
      handicapAfter: drift.Value(index),
      front9Score: drift.Value(front),
      back9Score: drift.Value(back),
      syncId: drift.Value('$demoSyncId-$_seasonVersion-$i'),
      isSynced: const drift.Value(true),
      playedAt: drift.Value(playedAt),
      createdAt: drift.Value(playedAt.add(const Duration(hours: 4, minutes: 20))),
      updatedAt: drift.Value(playedAt.add(const Duration(hours: 4, minutes: 20))),
    ));
    await db.insertHoleScores([for (final r in holeRows) r.copyWith(roundId: drift.Value(roundId))]);
  }

  // ── Profile: home club and the resulting index ──────────────────────────
  // The demo database is a file of its own (see databaseFileName) and may not
  // have the account's profile yet: give it one to hold the demo index.
  if (await db.getProfile(uid) == null) {
    await db.insertProfile(UserProfilesCompanion.insert(
      uid: drift.Value(uid),
      name: const drift.Value(demoPlayerName),
      role: const drift.Value('player'),
      profileComplete: const drift.Value(true),
    ));
  }
  await (db.update(db.userProfiles)..where((u) => u.uid.equals(uid))).write(UserProfilesCompanion(
    handicap: drift.Value(index),
    // Without this the account's starting 0.0 stays the Low Index and the
    // hard cap holds every later index at 5.0.
    anchorIndex: drift.Value(lowest),
    isProvisional: const drift.Value(false),
    provisionalRounds: drift.Value(roundCount),
    homeCourseId: drift.Value(home.course.id),
    homeCourseName: drift.Value(home.course.name),
  ));

  await _seedBagRangeAndNotes(db, uid, now, rng);

  debugPrint('DEMO: seeded $roundCount rounds, bag and range sessions for $uid (index $index)');
}

/// The bag, range sessions and yardage book notes. Each part is only added
/// when the account has none, so this is safe to run on every launch.
Future<void> _seedBagRangeAndNotes(AppDatabase db, String uid, DateTime now, Random rng) async {
  // ── The bag ─────────────────────────────────────────────────────────────
  final hasClubs = await (db.select(db.clubs)..where((c) => c.userId.equals(uid))).get();
  final clubIds = <String, int>{};
  if (hasClubs.isEmpty) {
    const bag = <(String, String, String, double?, double?)>[
      ('Driver', 'TaylorMade', 'Qi35', 10.5, 238),
      ('3 wood', 'TaylorMade', 'Qi35', 15, 215),
      ('4 hybrid', 'Titleist', 'GT2', 22, 195),
      ('5 iron', 'Mizuno', 'JPX925 Hot Metal', 23, 182),
      ('6 iron', 'Mizuno', 'JPX925 Hot Metal', 26, 171),
      ('7 iron', 'Mizuno', 'JPX925 Hot Metal', 30, 160),
      ('8 iron', 'Mizuno', 'JPX925 Hot Metal', 34, 148),
      ('9 iron', 'Mizuno', 'JPX925 Hot Metal', 39, 136),
      ('Pitching wedge', 'Mizuno', 'JPX925 Hot Metal', 44, 124),
      ('Gap wedge', 'Titleist', 'Vokey SM10', 50, 108),
      ('Sand wedge', 'Titleist', 'Vokey SM10', 56, 92),
      ('Lob wedge', 'Titleist', 'Vokey SM10', 60, 70),
      ('Putter', 'Scotty Cameron', 'Phantom 5', null, null),
    ];
    for (final (type, brand, model, loft, distance) in bag) {
      clubIds[type] = await db.into(db.clubs).insert(ClubsCompanion.insert(
        userId: uid,
        type: type,
        brand: drift.Value(brand),
        model: drift.Value(model),
        loft: drift.Value(loft),
        averageDistance: drift.Value(distance),
      ));
    }
  } else {
    for (final c in hasClubs) {
      clubIds[c.type] = c.id;
    }
  }

  // ── Range sessions ──────────────────────────────────────────────────────
  final hasPractice = await (db.select(db.practiceSessions)..where((p) => p.userId.equals(uid))).get();
  if (hasPractice.isEmpty && clubIds.isNotEmpty) {
    const plans = <(int, String, List<String>)>[
      (1, 'Karen Country Club range', ['7 iron', 'Pitching wedge', 'Driver']),
      (6, 'Karen Country Club range', ['Sand wedge', 'Gap wedge', '9 iron']),
      (13, 'Muthaiga Golf Club range', ['Driver', '3 wood', '4 hybrid']),
      (20, 'Karen Country Club range', ['7 iron', '5 iron', 'Pitching wedge']),
    ];
    for (final (daysAgo, place, clubs) in plans) {
      final start = DateTime(now.year, now.month, now.day, 17, 30).subtract(Duration(days: daysAgo));
      final usable = clubs.where(clubIds.containsKey).toList();
      if (usable.isEmpty) continue;
      final shotsPerClub = 12 + rng.nextInt(6);
      final sessionId = await db.into(db.practiceSessions).insert(PracticeSessionsCompanion.insert(
        userId: uid,
        startTime: drift.Value(start),
        endTime: drift.Value(start.add(Duration(minutes: 45 + rng.nextInt(20)))),
        locationName: drift.Value(place),
        totalBalls: drift.Value(shotsPerClub * usable.length),
        supabaseId: drift.Value('$demoSyncId-practice-$daysAgo'),
      ));
      var t = start;
      for (final club in usable) {
        final base = _carry[club] ?? 150;
        for (var s = 0; s < shotsPerClub; s++) {
          final roll = rng.nextDouble();
          final quality = roll < .2 ? 'GREAT' : roll < .62 ? 'GOOD' : roll < .88 ? 'OKAY' : 'MISS';
          final spread = switch (quality) { 'GREAT' => 3, 'GOOD' => 6, 'OKAY' => 11, _ => 25 };
          t = t.add(Duration(seconds: 50 + rng.nextInt(40)));
          await db.into(db.practiceShots).insert(PracticeShotsCompanion.insert(
            sessionId: sessionId,
            clubId: clubIds[club]!,
            distance: drift.Value((base + (rng.nextDouble() - .55) * 2 * spread).roundToDouble()),
            quality: drift.Value(quality),
            shotShape: drift.Value(['Straight', 'Left', 'Right', 'Left', 'Straight'][rng.nextInt(5)]),
            timestamp: drift.Value(t),
          ));
        }
      }
    }
  }

  // ── Yardage book notes ─────────────────────────────────────────────────
  final hasNotes = await (db.select(db.yardageNotes)..where((n) => n.userId.equals(uid))).get();
  if (hasNotes.isEmpty) {
    const notes = <(int, String, String, String?, int?)>[
      (3, 'Karen · Hole 7', 'Wind comes off the left. My 7 iron came up short twice, take the 6.', 'Karen Country Club', 7),
      (5, 'Muthaiga greens', 'Fast downhill, especially 4 and 12. Aim two cups high.', 'Muthaiga Golf Club', null),
      (6, 'Pulled irons', 'Ball a touch further back fixed the pull. 9 of 12 straight after that.', null, null),
    ];
    for (final (daysAgo, title, body, course, hole) in notes) {
      final at = DateTime(now.year, now.month, now.day, 19).subtract(Duration(days: daysAgo));
      await db.into(db.yardageNotes).insert(YardageNotesCompanion.insert(
        userId: uid,
        supabaseId: '$demoSyncId-note-$daysAgo',
        title: title,
        body: body,
        courseName: drift.Value(course),
        hole: drift.Value(hole),
        createdAt: drift.Value(at),
        updatedAt: drift.Value(at),
        synced: const drift.Value(true),
      ));
    }
  }
}

/// Typical carry in yards for the demo golfer.
const _carry = {
  'Driver': 238.0, '3 wood': 215.0, '4 hybrid': 195.0, '5 iron': 182.0, '7 iron': 160.0,
  '9 iron': 136.0, 'Pitching wedge': 124.0, 'Gap wedge': 108.0, 'Sand wedge': 92.0,
};

/// Distributes about [overPar] strokes across the holes, weighting harder
/// holes (lower stroke index), with the odd birdie and blow-up.
/// Hole scores whose adjusted gross (each hole capped at [caps]) is exactly
/// [target]: strokes are added to the hardest holes first, one a hole at a
/// time, and taken off the easiest holes first, down to par before any birdie.
@visibleForTesting
List<int> fitToAdjustedGross(List<int> scores, {required List<int> pars, required List<int> caps, required List<int> strokeIndexes, required int target}) {
  final out = List<int>.of(scores);
  int adjusted() => [for (var i = 0; i < out.length; i++) min(out[i], caps[i])].fold(0, (a, b) => a + b);
  final hardestFirst = [for (var i = 0; i < out.length; i++) i]..sort((a, b) => strokeIndexes[a].compareTo(strokeIndexes[b]));
  // Scores over a cap count as the cap: bring them down to it first.
  for (var i = 0; i < out.length; i++) {
    out[i] = min(out[i], caps[i]);
  }
  while (adjusted() < target) {
    var added = false;
    for (final i in hardestFirst) {
      if (adjusted() >= target) break;
      if (out[i] < caps[i]) {
        out[i]++;
        added = true;
      }
    }
    if (!added) break; // every hole at its cap
  }
  for (final floor in [0, -1]) {
    for (final i in hardestFirst.reversed) {
      while (adjusted() > target && out[i] > pars[i] + floor) {
        out[i]--;
      }
    }
  }
  return out;
}

List<int> _spreadOverPar(double overPar, List<CourseHole> holes, Random rng) {
  final result = List<int>.filled(holes.length, 0);
  for (var i = 0; i < holes.length; i++) {
    final si = holes[i].handicapIndex ?? (i + 1);
    final weight = (19 - si) / 18; // 1.0 on SI 1, ~0.06 on SI 18
    final expected = overPar / 18 * (0.55 + weight * 0.9);
    var strokes = expected.floor();
    if (rng.nextDouble() < expected - strokes) strokes++;
    if (rng.nextDouble() < .05) strokes -= 1; // birdie chance
    if (rng.nextDouble() < .04) strokes += 2; // the hole that got away
    result[i] = strokes;
  }
  return result;
}

class _DemoCourse {
  _DemoCourse(this.course, this.tee, this.holes);
  final Course course;
  final Tee tee;
  final List<CourseHole> holes;
}
