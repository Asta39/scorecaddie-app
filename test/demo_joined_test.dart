import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/database/demo_seed.dart';
import 'package:score_caddie/core/demo/demo_club.dart';

void main() {
  test('the demo golfer joined before the first round of the demo season', () {
    // You shows "Joined <month>" beside "20 rounds since August": the join
    // date can't be after the rounds it counts.
    final now = DateTime(2026, 12, 17, 13);
    final firstRound = now.subtract(Duration(days: 2 + (demoSeason.length - 1) * 7 + 2));
    expect(demoJoinedAt(now).isBefore(firstRound), isTrue);
  });

  test('and not long before it: a season, not years', () {
    final now = DateTime(2026, 12, 17);
    expect(now.difference(demoJoinedAt(now)).inDays, lessThan(200));
  });

  test('and made their friends after joining, not before', () {
    // A friend's page says "Friends since <month>".
    final now = DateTime(2026, 12, 17, 13);
    for (final f in DemoClub.friends(now: now)) {
      expect(f.addedAt.isAfter(demoJoinedAt(now)), isTrue, reason: f.friendName);
      expect(f.addedAt.isBefore(now), isTrue, reason: f.friendName);
    }
  });
}
