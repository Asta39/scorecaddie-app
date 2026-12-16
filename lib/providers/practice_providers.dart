import 'package:drift/drift.dart' as drift;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/database/database.dart' as db;
import 'auth_providers.dart';
import 'database_providers.dart';
import 'sync_providers.dart';

/// One club's average carry from range sessions.
class ClubCarry {
  const ClubCarry(this.club, this.yards, this.shots);
  final String club;
  final double yards;
  final int shots;
}

/// The carries for the yardage book, longest club first, and how many range
/// sessions they come from. Misses are left out: a topped ball says nothing
/// about how far the club goes.
class Carries {
  const Carries(this.clubs, this.sessions);
  final List<ClubCarry> clubs;
  final int sessions;
}

final carriesProvider = StreamProvider<Carries>((ref) {
  final database = ref.watch(databaseProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(const Carries([], 0));
  final shots = database.practiceShots;
  final sessions = database.practiceSessions;
  final clubs = database.clubs;
  final q = database.select(shots).join([
    drift.innerJoin(sessions, sessions.id.equalsExp(shots.sessionId)),
    drift.innerJoin(clubs, clubs.id.equalsExp(shots.clubId)),
  ])
    ..where(sessions.userId.equals(user.uid) & shots.distance.isNotNull() & shots.distance.isBiggerThanValue(0));
  return q.watch().map((rows) {
    final byClub = <String, List<double>>{};
    final used = <int>{};
    for (final r in rows) {
      final shot = r.readTable(shots);
      if (shot.quality == 'MISS') continue;
      byClub.putIfAbsent(r.readTable(clubs).type, () => []).add(shot.distance!);
      used.add(shot.sessionId);
    }
    final list = [
      for (final e in byClub.entries) ClubCarry(e.key, e.value.reduce((a, b) => a + b) / e.value.length, e.value.length),
    ]..sort((a, b) => b.yards.compareTo(a.yards));
    return Carries(list, used.length);
  });
});

/// The player's notes, newest first.
final yardageNotesProvider = StreamProvider<List<db.YardageNote>>((ref) {
  final database = ref.watch(databaseProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(const []);
  final t = database.yardageNotes;
  return (database.select(t)
        ..where((n) => n.userId.equals(user.uid) & n.deleted.equals(false))
        ..orderBy([(n) => drift.OrderingTerm.desc(n.updatedAt)]))
      .watch();
});

/// Writes and deletes notes on the phone, then lets sync carry them up.
final yardageNotesServiceProvider = Provider<YardageNotesService>((ref) => YardageNotesService(ref));

class YardageNotesService {
  YardageNotesService(this._ref);
  final Ref _ref;

  db.AppDatabase get _db => _ref.read(databaseProvider);

  void _push() => _ref.read(syncServiceProvider).syncYardageNotes();

  Future<void> save({db.YardageNote? existing, required String title, required String body, String? courseName, int? hole}) async {
    final user = _ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    final t = _db.yardageNotes;
    final now = DateTime.now();
    if (existing == null) {
      await _db.into(t).insert(db.YardageNotesCompanion.insert(
            userId: user.uid,
            supabaseId: const Uuid().v4(),
            title: title,
            body: body,
            courseName: drift.Value(courseName),
            hole: drift.Value(hole),
            createdAt: drift.Value(now),
            updatedAt: drift.Value(now),
          ));
    } else {
      await (_db.update(t)..where((n) => n.id.equals(existing.id))).write(db.YardageNotesCompanion(
            title: drift.Value(title),
            body: drift.Value(body),
            courseName: drift.Value(courseName),
            hole: drift.Value(hole),
            updatedAt: drift.Value(now),
            synced: const drift.Value(false),
          ));
    }
    _push();
  }

  Future<void> delete(db.YardageNote note) async {
    final t = _db.yardageNotes;
    await (_db.update(t)..where((n) => n.id.equals(note.id))).write(const db.YardageNotesCompanion(deleted: drift.Value(true), synced: drift.Value(false)));
    _push();
  }
}
