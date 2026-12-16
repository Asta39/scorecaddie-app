import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/utils/handicap_trend.dart';
import 'package:score_caddie/core/utils/whs_engine.dart';

void main() {
  // The demo season as first seeded (oldest first): its index went 14.0 after
  // the third round on 15 August, dipped to 12.0, and ends at 12.8.
  final days = [
    DateTime(2026, 8, 3), DateTime(2026, 8, 9), DateTime(2026, 8, 15), DateTime(2026, 8, 23), DateTime(2026, 8, 29),
    DateTime(2026, 9, 5), DateTime(2026, 9, 12), DateTime(2026, 9, 21), DateTime(2026, 9, 28), DateTime(2026, 10, 5),
    DateTime(2026, 10, 10), DateTime(2026, 10, 17), DateTime(2026, 10, 25), DateTime(2026, 11, 2), DateTime(2026, 11, 8),
    DateTime(2026, 11, 16), DateTime(2026, 11, 22), DateTime(2026, 11, 30), DateTime(2026, 12, 7), DateTime(2026, 12, 12),
  ];
  const diffs = <double>[16, 24, 16, 13, 16, 18, 14, 20, 17, 15, 13, 12, 14, 20, 15, 12, 18, 14, 14, 10];
  final history = WHSEngine.indexHistory([for (final (i, d) in diffs.indexed) (days[i], d)]);
  final now = DateTime(2026, 12, 17, 9, 41);

  group('"since <month>" has one baseline: the index going into that month', () {
    test('the index going into the month the record began is the first index', () {
      expect(history.first.index, 14.0);
      expect(indexGoingInto(history, DateTime(2026, 8)), 14.0);
    });

    test('the index going into a later month is the last one before it began', () {
      // Last round before 1 November: 25 October.
      final lastOct = history.lastWhere((p) => p.at.isBefore(DateTime(2026, 11)));
      expect(indexGoingInto(history, DateTime(2026, 11)), lastOct.index);
    });

    test('no index going into a month that ended before the first one', () {
      expect(indexGoingInto(history, DateTime(2026, 7)), isNull);
    });

    test('the handicap page year line agrees with Stats (12.8 from 14.0: down 1.2 since August)', () {
      // Stats: current index against the index going into the month of the first one.
      final stats = history.last.index - indexGoingInto(history, history.first.at)!;
      expect(stats.toStringAsFixed(1), '-1.2');
      expect(yearChangeLine(history, now), 'Down 1.2 since August');
    });
  });

  group('"Your lowest yet" means lower than every index before it', () {
    test('12.8 is not the lowest yet when the index was 12.0 in August', () {
      // WHS keeps no Low Index before 20 scores, so the Low Index is 12.8, but
      // the chart shows 12.0: "lowest yet" would be untrue.
      expect(history.last.low, 12.8);
      expect(isLowestYet(history), isFalse);
    });

    test('the lowest index so far is the lowest yet', () {
      final falling = WHSEngine.indexHistory([for (var i = 0; i < 6; i++) (days[i], 20.0 - i)]);
      expect(isLowestYet(falling), isTrue);
    });
  });
}
