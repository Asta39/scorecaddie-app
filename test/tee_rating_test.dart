import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/database/database.dart';
import 'package:score_caddie/core/utils/tee_rating.dart';

Tee _tee(double rating, int slope) => Tee(id: 1, courseId: 1, name: 'Red', gender: 'M', courseRating: rating, slopeRating: slope);

void main() {
  test('placeholder rating is not shown', () {
    // Tees synced without a published rating are stored as 72.0 / 113.
    expect(_tee(72.0, 113).hasPublishedRating, isFalse);
    expect(_tee(70.2, 124).hasPublishedRating, isTrue);
    expect(_tee(67.5, 113).hasPublishedRating, isTrue);
    expect(_tee(72.0, 128).hasPublishedRating, isTrue);
  });
}
