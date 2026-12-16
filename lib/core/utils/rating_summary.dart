import '../database/database.dart';

/// A provider's rating and review count. The reviews on the page are the
/// truth; the stored rating can lag behind them or be a placeholder, so it is
/// only used when no reviews are loaded. Every screen that shows a coach's or
/// caddie's rating uses this, so they agree.
({double rating, int count}) ratingSummary(List<Review> reviews, {double? storedRating, int? storedCount}) {
  if (reviews.isEmpty) return (rating: storedRating ?? 0, count: storedCount ?? 0);
  final total = reviews.fold<int>(0, (a, r) => a + r.rating);
  return (rating: total / reviews.length, count: reviews.length);
}
