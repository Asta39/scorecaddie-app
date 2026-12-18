import 'package:supabase_flutter/supabase_flutter.dart';

/// A club's `club_id` (on memberships, competitions, club posts and admin
/// notices) is its `clubs.id` uuid. Holes, tees and rounds are keyed on the
/// club's `"Course"` id instead, which `clubs.course_id` holds.
final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

/// Whether [id] has the shape of a `clubs.id`. Querying `clubs.id` with any
/// other text is a Postgres error, so check this first.
bool looksLikeClubsId(String id) => _uuid.hasMatch(id);

/// The `"Course"` id for a competition's or membership's [clubId], or null
/// when the club has no course linked. A value that is not a clubs id (older
/// rows that stored the Course id directly) is returned as it is.
Future<String?> courseIdForClub(SupabaseClient client, String clubId) async {
  if (!looksLikeClubsId(clubId)) return clubId;
  final row = await client.from('clubs').select('course_id').eq('id', clubId).maybeSingle();
  if (row == null) return clubId;
  return row['course_id'] as String?;
}
