import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/database/demo_seed.dart';
import 'package:score_caddie/core/utils/handicap_trend.dart';
import 'package:score_caddie/core/utils/whs_engine.dart';

void main() {
  final start = DateTime(2026, 8, 3);
  final history = WHSEngine.indexHistory([
    for (final (i, d) in demoSeason.indexed) (start.add(Duration(days: 7 * i)), d),
  ]);

  group('the demo season tells one story', () {
    test('20 rounds, improving: the index ends well below where it started', () {
      expect(demoSeason, hasLength(20));
      expect(history.first.index - history.last.index, greaterThan(1));
    });

    test('the latest index is the lowest yet and is the WHS Low Index', () {
      // So Today's "Low", the chart under it and "Your lowest yet" agree.
      expect(isLowestYet(history), isTrue);
      expect(history.last.low, history.last.index);
    });
  });

  group('fitToAdjustedGross', () {
    test('adds strokes until the adjusted total is the target, without passing a cap', () {
      final scores = [4, 4, 3, 5];
      final caps = [6, 5, 5, 7];
      final out = fitToAdjustedGross(scores, pars: [4, 4, 3, 5], caps: caps, strokeIndexes: [1, 2, 3, 4], target: 20);
      expect([for (var i = 0; i < 4; i++) out[i] < caps[i] ? out[i] : caps[i]].reduce((a, b) => a + b), 20);
      for (var i = 0; i < 4; i++) {
        expect(out[i], lessThanOrEqualTo(caps[i]));
      }
    });

    test('takes strokes off the easiest holes first, never below a birdie', () {
      final out = fitToAdjustedGross([6, 5, 5, 6], pars: [4, 4, 3, 5], caps: [6, 6, 5, 7], strokeIndexes: [1, 2, 3, 4], target: 18);
      expect(out.reduce((a, b) => a + b), 18);
      expect(out[3], greaterThanOrEqualTo(4));
      expect(out[0], 6); // the hardest hole keeps its strokes longest
    });
  });
}
