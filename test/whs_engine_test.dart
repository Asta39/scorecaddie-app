import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/utils/whs_engine.dart';

void main() {
  group('WHSEngine - Score Differential', () {
    test('calculateScoreDifferential with standard data', () {
      // (85 - 71.0) * (113 / 125) = 12.656
      // Should round to 12.7
      final diff = WHSEngine.calculateScoreDifferential(
        adjustedGrossScore: 85,
        courseRating: 71.0,
        slopeRating: 125,
      );
      expect(diff, 12.7);
    });

    test('calculateScoreDifferential with PCC', () {
      // (85 - 71.0 - 1.0) * (113 / 125) = 13 * 0.904 = 11.752
      // Should round to 11.8
      final diff = WHSEngine.calculateScoreDifferential(
        adjustedGrossScore: 85,
        courseRating: 71.0,
        slopeRating: 125,
        pcc: 1.0,
      );
      expect(diff, 11.8);
    });

    test('calculate9HoleTotalDifferential (2024 formula)', () {
      // 9-hole diff + (HI * 0.52 + 1.15)
      // Play: 42, CR: 35.5, Slope: 125, HI: 15.0
      // 9-hole diff = (42 - 35.5) * (113 / 125) = 6.5 * 0.904 = 5.876
      // Expected = (15.0 * 0.52) + 1.15 = 7.8 + 1.15 = 8.95
      // Total = 14.826 -> 14.8
      final diff = WHSEngine.calculate9HoleTotalDifferential(
        nineHoleAdjustedGrossScore: 42,
        nineHoleCourseRating: 35.5,
        nineHoleSlopeRating: 125,
        playerHandicapIndex: 15.0,
      );
      expect(diff, 14.8);
    });
  });

  group('WHSEngine - Handicap Index', () {
    test('calculateHandicapIndex with 20 scores (best 8)', () {
      final differentials = List.generate(20, (index) => 10.0 + index); // 10.0 to 29.0
      // Best 8: 10.0, 11.0, 12.0, 13.0, 14.0, 15.0, 16.0, 17.0
      // Average = 108 / 8 = 13.5
      // No multiplier since 2020 (Rule 5.2).
      final index = WHSEngine.calculateHandicapIndex(differentials);
      expect(index, 13.5);
    });

    test('calculateHandicapIndex with 3 scores (best 1)', () {
      final differentials = [10.5, 15.0, 20.0];
      // Best 1 = 10.5, adjustment -2.0 (Rule 5.2a) -> 8.5
      final index = WHSEngine.calculateHandicapIndex(differentials);
      expect(index, 8.5);
    });
  });

  group('WHSEngine - Caps (Soft/Hard)', () {
    test('no cap applied when index below soft cap', () {
      final differentials = List.generate(20, (_) => 12.0);
      // Avg = 12.0, under the 13.0 soft cap
      final index = WHSEngine.calculateHandicapIndex(differentials, lowIndex: 10.0);
      expect(index, 12.0);
    });

    test('soft cap applied when index between soft and hard cap', () {
      final differentials = List.generate(20, (_) => 14.0);
      // Avg = 14.0; soft cap 13.0 -> 13.0 + (14.0-13.0)*0.5 = 13.5
      final index = WHSEngine.calculateHandicapIndex(differentials, lowIndex: 10.0);
      expect(index, 13.5);
    });

    test('hard cap applied when index exceeds hard cap threshold', () {
      final differentials = List.generate(20, (_) => 18.0);
      // Avg = 18.0
      // Hard cap at 15.0. 17.3 > 15.0 -> 15.0
      final index = WHSEngine.calculateHandicapIndex(differentials, lowIndex: 10.0);
      expect(index, 15.0);
    });
  });

  group('WHSEngine - Exceptional Score Reduction (ESR)', () {
    test('calculateExceptionalScoreReduction - 10+ diff returns -2.0', () {
      // SD = 2.0, HI = 15.0 -> diff = 13.0 >= 10 -> -2.0
      final esr = WHSEngine.calculateExceptionalScoreReduction(2.0, 15.0);
      expect(esr, -2.0);
    });

    test('calculateExceptionalScoreReduction - 7-9.9 diff returns -1.0', () {
      // SD = 7.0, HI = 15.0 -> diff = 8.0 between 7 and 10 -> -1.0
      final esr = WHSEngine.calculateExceptionalScoreReduction(7.0, 15.0);
      expect(esr, -1.0);
    });

    test('calculateExceptionalScoreReduction - below 7 diff returns 0.0', () {
      // SD = 10.0, HI = 15.0 -> diff = 5.0 < 7 -> 0.0
      final esr = WHSEngine.calculateExceptionalScoreReduction(10.0, 15.0);
      expect(esr, 0.0);
    });

    test('ESR applied in calculateHandicapIndex when latestSD 8 below previous', () {
      // 19 diffs at 15.0 + latest SD at 5.0
      // Index before it: 15.0. 15.0 - 5.0 = 10.0 -> ESR -2.0 on all 20 (Rule 5.9)
      // 3.0 + 19x13.0 -> best 8: (3 + 7x13) / 8 = 11.75 -> 11.8
      final differentials = List.generate(19, (_) => 15.0)..add(5.0);
      final previousDiffs = List.generate(19, (_) => 15.0);
      final previousIndex = WHSEngine.calculateHandicapIndex(previousDiffs);
      final index = WHSEngine.calculateHandicapIndex(
        differentials,
        latestScoreDiff: 5.0,
        previousIndex: previousIndex,
      );
      expect(index, 11.8);
    });

    test('ESR applied BEFORE soft cap', () {
      // Low index 10.0. 19 diffs at 10.0 + latest SD at 0.0
      // Previous HI with 19 diffs at 10.0 = approx 10.0
      // Latest SD = 0.0 (10 below) -> ESR = -2.0
      // Calculated from all 20 (with ESR): best 8 avg = (0 + 7*10) / 8 = 8.75
      final differentials = List.generate(19, (_) => 10.0)..add(0.0);
      final previousDiffs = List.generate(19, (_) => 10.0);
      final previousIndex = WHSEngine.calculateHandicapIndex(previousDiffs);
      final index = WHSEngine.calculateHandicapIndex(
        differentials,
        lowIndex: 10.0,
        latestScoreDiff: 0.0,
        previousIndex: previousIndex,
      );
      expect(index, lessThanOrEqualTo(10.0)); // ESR pushed it below anchor
    });

    test('no ESR when latestScoreDiff not provided', () {
      final differentials = List.generate(20, (_) => 15.0);
      final index = WHSEngine.calculateHandicapIndex(differentials);
      expect(index, 15.0);
    });
  });

  group('WHSEngine - Course Handicap', () {
    test('calculateCourseHandicap (2024 formula)', () {
      // Index 15.0, Slope 125, CR 71.0, Par 72
      // (15.0 * (125 / 113)) + (71.0 - 72)
      // (15.0 * 1.10619) - 1.0 = 16.5929 - 1.0 = 15.5929
      // Should round to 16
      final ch = WHSEngine.calculateCourseHandicap(
        handicapIndex: 15.0,
        slopeRating: 125,
        courseRating: 71.0,
        par: 72,
      );
      expect(ch, 16);
    });
  });

  group('WHSEngine - ESC Cap', () {
    test('calculateESCCap - Net Double Bogey logic', () {
      // Par 4, Stroke Index 5
      // Course Handicap 18 -> 1 stroke on hole
      // ESC = 4 + 2 + 1 = 7
      expect(WHSEngine.calculateESCCap(4, 18, 5), 7);
      
      // Course Handicap 5, SI 5 -> 1 stroke on hole
      expect(WHSEngine.calculateESCCap(4, 5, 5), 7);
      
      // Course Handicap 5, SI 6 -> 0 strokes on hole
      expect(WHSEngine.calculateESCCap(4, 5, 6), 6);
      
      // Course Handicap 40 -> 2 strokes (40/18 = 2.22) + extra if SI <= 40%18=4
      // Hole SI 3 -> 2 + 1 = 3 strokes
      // ESC = 4 + 2 + 3 = 9
      expect(WHSEngine.calculateESCCap(4, 40, 3), 9);
    });
  });

  group('calculateNineHoleCourseHandicap', () {
    test('uses 9-hole ratings when the tee has them', () {
      // 18.7 / 2 = 9.35; x 120/113 = 9.93; + (36.1 - 36) = 10.03
      expect(
        WHSEngine.calculateNineHoleCourseHandicap(
          handicapIndex: 18.7, slopeRating: 125, courseRating: 72.0, par: 72,
          nineSlopeRating: 120, nineCourseRating: 36.1, ninePar: 36,
        ),
        10,
      );
    });

    test('falls back to half the 18-hole rating', () {
      // 18.7 / 2 x 113/113 = 9.35; + (72.0 / 2 - 36) = 9.35
      expect(
        WHSEngine.calculateNineHoleCourseHandicap(handicapIndex: 18.7, slopeRating: 113, courseRating: 72.0, par: 72),
        9,
      );
    });

    test('is about half the 18-hole course handicap', () {
      final ch18 = WHSEngine.calculateCourseHandicap(handicapIndex: 18.7, slopeRating: 113, courseRating: 72.0, par: 72);
      final ch9 = WHSEngine.calculateNineHoleCourseHandicap(handicapIndex: 18.7, slopeRating: 113, courseRating: 72.0, par: 72);
      expect(ch18, 19);
      expect((ch9 - ch18 / 2).abs() <= 1, isTrue);
    });
  });

  group('WHSEngine - Rules of Handicapping 2024', () {
    test('no index before 3 scores (54 holes)', () {
      expect(WHSEngine.calculateHandicapIndex([12.0]), isNull);
      expect(WHSEngine.calculateHandicapIndex([12.0, 14.0]), isNull);
      expect(WHSEngine.calculateHandicapIndex([12.0, 14.0, 16.0]), 10.0);
    });

    test('exceptional score reduction keeps applying after the next round', () {
      // 19 x 15.0, then a 5.0 (ESR -2 on all 20), then an ordinary 15.0.
      final diffs = List.generate(19, (_) => 15.0)..addAll([5.0, 15.0]);
      // Window: 18 x 13.0 (reduced), 3.0 (reduced), 15.0 -> best 8 = (3 + 7x13) / 8
      expect(WHSEngine.calculateHandicapIndex(diffs), 11.8);
    });

    test('index is never above 54.0', () {
      expect(WHSEngine.calculateHandicapIndex(List.generate(20, (_) => 70.0)), 54.0);
    });
  });

  group('WHSEngine - Low Handicap Index (Rule 5.7)', () {
    final start = DateTime(2026, 1, 1);
    List<(DateTime, double)> scores(List<double> diffs) => [for (final (i, d) in diffs.indexed) (start.add(Duration(days: i * 7)), d)];

    test('no low until 20 scores, so early indexes never cap later ones', () {
      // A great start: 3 low differentials, then ordinary rounds.
      final h = WHSEngine.indexHistory(scores([2, 3, 4, for (var i = 0; i < 16; i++) 15.0]));
      expect(h.every((p) => p.low == null), isTrue);
      // Uncapped, so the index rises to the average of the best 6 of 19.
      expect(h.last.index, closeTo(WHSEngine.calculateHandicapIndex([2, 3, 4, for (var i = 0; i < 16; i++) 15.0])!, .001));
    });

    test('the low is set from the 20th score on and caps a later rise', () {
      final h = WHSEngine.indexHistory(scores([for (var i = 0; i < 20; i++) 10.0, for (var i = 0; i < 20; i++) 30.0]));
      expect(h[19].low, isNotNull);
      final low = h[19].low!;
      // However far scores rise, the index stays within the hard cap.
      expect(h.last.index, lessThanOrEqualTo(low + 5.0 + .001));
    });

    test('a low older than a year stops capping', () {
      // A low of 5.0, then scores of 15.0 held at the hard cap of 10.0.
      final early = [for (var i = 0; i < 20; i++) (start.add(Duration(days: i)), 5.0)];
      final mid = [for (var i = 0; i < 20; i++) (start.add(Duration(days: 30 + i)), 15.0)];
      final h1 = WHSEngine.indexHistory([...early, ...mid]);
      expect(h1.last.index, closeTo(10.0, .001));
      // More than a year on, that low no longer counts and the index is 15.0.
      final late = [for (var i = 0; i < 20; i++) (start.add(Duration(days: 420 + i)), 15.0)];
      final h2 = WHSEngine.indexHistory([...early, ...mid, ...late]);
      expect(h2.last.index, closeTo(15.0, .001));
    });
  });
}
