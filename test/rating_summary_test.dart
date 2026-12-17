import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/database/database.dart';
import 'package:score_caddie/core/utils/rating_summary.dart';

Review _review(int id, int stars) => Review(id: id, providerId: 'c', playerId: 'p$id', playerName: 'P$id', rating: stars, comment: '', createdAt: DateTime(2026, 12, 1));

void main() {
  test('rating comes from the reviews shown', () {
    // The coach's You page and public page must agree: three 5-star reviews read 5.0, not the stored 4.9.
    final s = ratingSummary([_review(1, 5), _review(2, 5), _review(3, 5)], storedRating: 4.9, storedCount: 38);
    expect(s.rating, 5.0);
    expect(s.count, 3);
  });

  test('stored rating is used when no reviews are loaded', () {
    final s = ratingSummary(const [], storedRating: 4.9, storedCount: 38);
    expect(s.rating, 4.9);
    expect(s.count, 38);
  });

  test('a pro with no reviews has no rating, not the stored 5.0 placeholder', () {
    // User.rating defaults to 5.0; a new coach with no reviews has earned nothing.
    for (final stored in [0, null]) {
      final s = ratingSummary(const [], storedRating: 5.0, storedCount: stored);
      expect(s.rating, 0, reason: 'storedCount $stored');
      expect(s.count, 0, reason: 'storedCount $stored');
    }
  });
}
