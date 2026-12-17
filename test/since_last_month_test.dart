import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/utils/handicap_trend.dart';
import 'package:score_caddie/core/utils/whs_engine.dart';

void main() {
  // Weekly rounds from August, improving; "now" is mid-December.
  final start = DateTime(2026, 8, 3);
  const diffs = <double>[17, 20, 16, 18, 15, 17, 19, 14, 16, 15, 13, 17, 13, 12, 15, 13, 11, 14, 12, 10];
  final history = WHSEngine.indexHistory([for (final (i, d) in diffs.indexed) (start.add(Duration(days: 7 * i)), d)]);
  final now = DateTime(2026, 12, 17, 13);

  test('You\'s "since Nov" measures from the index going into November, like the handicap record', () {
    expect(lastMonthLabel(now), 'Nov');
    expect(lastMonthBaseline(history, now), indexGoingInto(history, DateTime(2026, 11)));
  });

  test('not from the index 30 days ago, which is a different number here', () {
    final thirtyDaysAgo = history.where((p) => p.at.isBefore(now.subtract(const Duration(days: 30)))).last.index;
    expect(lastMonthBaseline(history, now), isNot(thirtyDaysAgo));
  });

  test('in January, last month is December of the year before', () {
    expect(lastMonthLabel(DateTime(2027, 1, 5)), 'Dec');
  });
}
