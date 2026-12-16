import '../database/database.dart' as db;

/// How close the player is to one achievement: [fraction] from 0 to just
/// under 1, and a line saying where they are ("Your best is 82. Three shots
/// to go.").
class AchievementProgress {
  const AchievementProgress(this.fraction, this.how);
  final double fraction;
  final String how;
}

const _words = ['no', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten'];
String _count(int n) => n >= 1 && n <= 10 ? _words[n] : '$n';
double _clamp(double v) => v.clamp(0.0, .99);

/// Progress towards the locked achievements that have a number to chase,
/// worked out the same way as [AchievementService] checks them, keyed by
/// achievement id. Achievements with nothing to measure (a first eagle, a
/// round in the rain) aren't in the map.
///
/// [holes] is each round's hole scores; holes with no score (0) don't count.
Map<String, AchievementProgress> achievementProgress({
  required List<db.Round> rounds,
  required Map<int, List<db.HoleScore>> holes,
  required int clubs,
  required int weeklyStreak,
}) {
  final out = <String, AchievementProgress>{};
  List<db.HoleScore> played(int roundId) => (holes[roundId] ?? const <db.HoleScore>[]).where((h) => h.score > 0).toList();

  // Rounds of 18 with every hole scored: the ones whole-round badges look at.
  final full = [
    for (final r in rounds)
      if (r.holesPlayed >= 18 && played(r.id).length >= 18) r,
  ];

  // ── Breaking 100, 90, 80 ──
  final eighteen = rounds.where((r) => r.holesPlayed >= 18).map((r) => r.totalScore).toList();
  if (eighteen.isNotEmpty) {
    final best = eighteen.reduce((a, b) => a < b ? a : b);
    for (final (id, target) in [('score_100', 100), ('score_90', 90), ('score_80', 80)]) {
      final toGo = best - (target - 1);
      if (toGo <= 0) continue;
      out[id] = AchievementProgress(_clamp(1 - toGo / 25), 'Your best is $best. ${_count(toGo)} ${toGo == 1 ? 'shot' : 'shots'} to go.');
    }
  }

  // ── A round without a bogey ──
  if (full.isNotEmpty) {
    final fewest = full.map((r) => played(r.id).where((h) => h.score > h.par).length).reduce((a, b) => a < b ? a : b);
    if (fewest > 0) {
      out['bogey_free'] = AchievementProgress(_clamp(1 - fewest / 8), 'Your best is $fewest ${fewest == 1 ? 'bogey' : 'bogeys'} in a round.');
    }
  }

  // ── Pars in a round ──
  final mostPars = rounds.isEmpty ? 0 : rounds.map((r) => played(r.id).where((h) => h.score == h.par).length).reduce((a, b) => a > b ? a : b);
  if (mostPars > 0 && mostPars < 9) {
    out['par_master'] = AchievementProgress(_clamp(mostPars / 9), 'Your best is $mostPars ${mostPars == 1 ? 'par' : 'pars'} in a round.');
  }

  // ── Putts in a round (every hole's putts tracked) ──
  final putted = [
    for (final r in full)
      if (played(r.id).where((h) => h.putts != null).length >= 18) played(r.id).fold<int>(0, (s, h) => s + (h.putts ?? 0)),
  ].where((p) => p > 0).toList();
  if (putted.isNotEmpty) {
    final fewest = putted.reduce((a, b) => a < b ? a : b);
    if (fewest >= 30) out['putt_pro'] = AchievementProgress(_clamp(1 - (fewest - 29) / 15), 'Your best is $fewest putts in a round.');
    if (fewest > 25) out['sub_30_putts'] = AchievementProgress(_clamp(1 - (fewest - 25) / 15), 'Your best is $fewest putts in a round.');
  }

  // ── Greens in regulation ──
  final greens = [
    for (final r in rounds) played(r.id).where((h) => h.putts != null && h.score - h.putts! <= h.par - 2).length,
  ];
  final mostGreens = greens.isEmpty ? 0 : greens.reduce((a, b) => a > b ? a : b);
  if (mostGreens > 0 && mostGreens < 12) {
    out['gir_master'] = AchievementProgress(_clamp(mostGreens / 12), 'Your best is $mostGreens greens in a round.');
  }

  // ── Runs of pars and birdies (holes next to each other) ──
  int longestRun(bool Function(db.HoleScore) hit) {
    var best = 0;
    for (final r in rounds) {
      final hs = played(r.id)..sort((a, b) => a.holeNumber.compareTo(b.holeNumber));
      var run = 0;
      int? last;
      for (final h in hs) {
        if (last != null && h.holeNumber != last + 1) run = 0;
        last = h.holeNumber;
        run = hit(h) ? run + 1 : 0;
        if (run > best) best = run;
      }
    }
    return best;
  }

  final parRun = longestRun((h) => h.score == h.par);
  for (final (id, target) in [('streak_par_3', 3), ('lucky_7', 7)]) {
    if (parRun > 0 && parRun < target) out[id] = AchievementProgress(_clamp(parRun / target), 'Your best is $parRun ${parRun == 1 ? 'par' : 'pars'} in a row.');
  }
  final birdieRun = longestRun((h) => h.score == h.par - 1);
  for (final (id, target) in [('streak_birdie_2', 2), ('streak_birdie_3', 3)]) {
    if (birdieRun > 0 && birdieRun < target) out[id] = AchievementProgress(_clamp(birdieRun / target), 'Your best is $birdieRun ${birdieRun == 1 ? 'birdie' : 'birdies'} in a row.');
  }

  // ── Counts ──
  void count(String id, int have, int target, String what) {
    if (have <= 0 || have >= target) return;
    out[id] = AchievementProgress(_clamp(have / target), '$have of $target $what. ${_count(target - have)} to go.');
  }

  count('round_10', rounds.length, 10, 'rounds');
  count('round_50', rounds.length, 50, 'rounds');
  count('round_100', rounds.length, 100, 'rounds');
  final courses = rounds.map((r) => r.courseId).toSet().length;
  count('course_5', courses, 5, 'courses');
  count('course_10', courses, 10, 'courses');
  count('new_bag', clubs, 14, 'clubs in your bag');
  for (final (id, target) in [('streak_week_4', 4), ('streak_week_12', 12), ('streak_week_26', 26), ('streak_week_52', 52)]) {
    if (weeklyStreak > 0 && weeklyStreak < target) {
      out[id] = AchievementProgress(_clamp(weeklyStreak / target), '$weeklyStreak ${weeklyStreak == 1 ? 'week' : 'weeks'} in a row so far. ${_count(target - weeklyStreak)} to go.');
    }
  }
  return out;
}
