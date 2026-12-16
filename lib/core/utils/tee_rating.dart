import '../database/database.dart';

/// Tees synced without a published rating are stored with the WHS neutral
/// values (course rating 72.0, slope 113) so the handicap maths still runs.
/// Those numbers aren't the course's, so screens don't show them as if they were.
extension TeeRating on Tee {
  bool get hasPublishedRating => !(courseRating == 72.0 && slopeRating == 113);
}
