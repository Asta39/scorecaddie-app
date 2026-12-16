import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/database/database.dart';
import 'package:score_caddie/core/services/achievement_progress.dart';

void main() {
  final now = DateTime(2026, 12, 1);
  Round round(int id, int total, {int course = 1}) => Round(
        id: id,
        userId: 'u',
        courseId: course,
        totalScore: total,
        holesPlayed: 18,
        playedAt: now,
        isSynced: true,
        useForAnalytics: true,
        courseName: 'Course',
        coursePar: 72,
        scoreVsPar: total - 72,
        tee: 'White',
        notes: '',
        createdAt: now,
        updatedAt: now,
        source: 'live',
      );
  // 18 par 4s: [scores] holes from 1, then the rest as given by [rest].
  List<HoleScore> holes(int roundId, List<int> scores, {int rest = 5, int? putts}) => [
        for (var n = 1; n <= 18; n++)
          HoleScore(id: roundId * 100 + n, roundId: roundId, holeNumber: n, par: 4, score: n <= scores.length ? scores[n - 1] : rest, putts: putts, isSynced: true),
      ];

  test('shots to go on breaking 80 count from 79', () {
    final p = achievementProgress(rounds: [round(1, 82)], holes: {}, clubs: 0, weeklyStreak: 0);
    expect(p['score_80']!.how, 'Your best is 82. Three shots to go.');
    expect(p.containsKey('score_90'), isFalse); // already broken
  });

  test('fewest bogeys and longest par run come from full rounds', () {
    final p = achievementProgress(rounds: [round(1, 75)], holes: {1: holes(1, [4, 4, 4, 4, 3], rest: 4)..[17] = HoleScore(id: 118, roundId: 1, holeNumber: 18, par: 4, score: 6, isSynced: true)}, clubs: 0, weeklyStreak: 0);
    expect(p['bogey_free']!.how, 'Your best is 1 bogey in a round.');
    // Holes 1–4 are pars, 5 a birdie, 6–17 pars: a run of 12, so both par runs are done.
    expect(p.containsKey('streak_par_3'), isFalse);
    expect(p['streak_birdie_2']!.how, 'Your best is 1 birdie in a row.');
  });

  test('counts say how many to go, and finished ones drop out', () {
    final p = achievementProgress(rounds: [for (var i = 1; i <= 8; i++) round(i, 95, course: i)], holes: {}, clubs: 13, weeklyStreak: 3);
    expect(p['round_10']!.how, '8 of 10 rounds. Two to go.');
    expect(p.containsKey('course_5'), isFalse);
    expect(p['course_10']!.how, '8 of 10 courses. Two to go.');
    expect(p['new_bag']!.how, '13 of 14 clubs in your bag. One to go.');
    expect(p['streak_week_4']!.how, '3 weeks in a row so far. One to go.');
    expect(p['round_10']!.fraction, closeTo(.8, .001));
  });
}
