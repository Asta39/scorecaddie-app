import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/app_config.dart';
import '../core/demo/demo_club.dart';
import '../core/database/database.dart' as db;
import '../core/services/friend_service.dart';
import '../core/services/leaderboard_service.dart';
import 'database_providers.dart';
import 'auth_providers.dart';
import 'sync_providers.dart';

final friendServiceProvider = Provider<FriendService>((ref) {
  final database = ref.watch(databaseProvider);
  final sync = ref.watch(syncServiceProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  final supabaseClient = ref.watch(supabaseClientProvider);

  final service = FriendService(database, sync, user?.id, supabaseClient);

  // Auto-generate a Friend Code in the background the moment a user logs in.
  // This is intentionally fire-and-forget — no await, non-fatal if it fails.
  if (user != null) {
    service.ensureFriendCode();
  }

  return service;
});


/// DEMO_MODE: friends and requests live here, never on the server.
final demoFriendsProvider = StateProvider<List<db.Friend>>((ref) => DemoClub.friends());
final demoFriendRequestsProvider = StateProvider<List<Map<String, dynamic>>>((ref) => DemoClub.requests());

final friendsProvider = StreamProvider<List<db.Friend>>((ref) {
  if (AppConfig.demoMode) return Stream.value(ref.watch(demoFriendsProvider));
  final database = ref.watch(databaseProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);
  return (database.select(database.friends)..where((f) => f.userId.equals(user.id))).watch();
});

/// Requests waiting for me. Watching it also keeps the friends list in step
/// with the server (see FriendService.watchIncomingRequests).
final friendRequestsProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  if (AppConfig.demoMode) return Stream.value(ref.watch(demoFriendRequestsProvider));
  final service = ref.watch(friendServiceProvider);
  return service.watchIncomingRequests();
});

/// A friend's handicap and their latest round.
class FriendInfo {
  const FriendInfo({this.handicap, this.lastCourse, this.lastScore, this.lastAt, this.change});
  final double? handicap;
  final String? lastCourse;
  final int? lastScore;
  final DateTime? lastAt;

  /// How their latest round moved their index (negative is better).
  final double? change;
}

/// [FriendInfo] for golfers, keyed by id. The family key is their ids
/// joined with commas, so the same set shares one fetch.
final friendInfoProvider = FutureProvider.autoDispose.family<Map<String, FriendInfo>, String>((ref, key) async {
  final ids = key.split(',').where((s) => s.isNotEmpty).toList();
  if (ids.isEmpty) return const {};
  if (AppConfig.demoMode) {
    final now = DateTime.now();
    return {
      for (final id in ids)
        if (DemoClub.friendRounds[id] case final r?)
          id: FriendInfo(handicap: r.hi, lastCourse: r.course, lastScore: r.score, lastAt: now.subtract(Duration(days: r.daysAgo)), change: r.change),
    };
  }
  final supabase = ref.watch(supabaseClientProvider);
  final out = <String, FriendInfo>{};
  try {
    final people = List<Map<String, dynamic>>.from(await supabase.from('UserPublic').select('id, handicapIndex').inFilter('id', ids));
    final hi = {for (final p in people) p['id'] as String: (p['handicapIndex'] as num?)?.toDouble()};
    final rounds = List<Map<String, dynamic>>.from(await supabase
        .from('Round')
        .select('userId, courseName, totalScore, playedAt, handicapBefore, handicapAfter')
        .inFilter('userId', ids)
        .order('playedAt', ascending: false)
        .limit(ids.length * 5));
    final latest = <String, Map<String, dynamic>>{};
    for (final r in rounds) {
      latest.putIfAbsent(r['userId'] as String, () => r);
    }
    for (final id in ids) {
      final r = latest[id];
      final before = (r?['handicapBefore'] as num?)?.toDouble();
      final after = (r?['handicapAfter'] as num?)?.toDouble();
      out[id] = FriendInfo(
        handicap: hi[id] ?? after,
        lastCourse: r?['courseName'] as String?,
        lastScore: r?['totalScore'] as int?,
        lastAt: r == null ? null : DateTime.tryParse('${r['playedAt']}'),
        change: before != null && after != null ? after - before : null,
      );
    }
  } catch (e) {
    debugPrint('friendInfoProvider: $e');
  }
  return out;
});

/// One of a golfer's rounds, as their profile shows it.
class PlayerRound {
  const PlayerRound({required this.at, required this.course, required this.score, this.par, this.holes = 18, this.handicapAfter});
  final DateTime at;
  final String course;
  final int score;
  final int? par;
  final int holes;
  final double? handicapAfter;
}

/// A golfer's rounds, newest first (rounds are readable by signed-in players).
final playerRoundsProvider = FutureProvider.autoDispose.family<List<PlayerRound>, String>((ref, uid) async {
  if (AppConfig.demoMode && DemoClub.isMember(uid)) {
    return [for (final r in DemoClub.history(uid)) PlayerRound(at: r.at, course: r.course, score: r.score, par: r.par, holes: r.holes, handicapAfter: r.hi)];
  }
  final rows = List<Map<String, dynamic>>.from(await ref
      .watch(supabaseClientProvider)
      .from('Round')
      .select('courseName, totalScore, coursePar, holesPlayed, playedAt, handicapAfter')
      .eq('userId', uid)
      .order('playedAt', ascending: false)
      .limit(60));
  return [
    for (final r in rows)
      if (DateTime.tryParse('${r['playedAt']}') case final at?)
        PlayerRound(
          at: at.toLocal(),
          course: (r['courseName'] as String?)?.trim().isNotEmpty == true ? (r['courseName'] as String).trim() : 'Unknown course',
          score: (r['totalScore'] as num?)?.toInt() ?? 0,
          par: (r['coursePar'] as num?)?.toInt(),
          holes: (r['holesPlayed'] as num?)?.toInt() ?? 18,
          handicapAfter: (r['handicapAfter'] as num?)?.toDouble(),
        ),
  ];
});

final leaderboardStreamProvider = StreamProvider.family<List<LeaderboardEntry>, LeaderboardParams>((ref, params) {
  final service = ref.watch(leaderboardServiceProvider);
  final auth = ref.watch(authStateProvider);
  final user = auth.valueOrNull;

  if (AppConfig.demoMode) {
    final p = ref.watch(userProfileProvider).valueOrNull;
    final name = p?.name.trim() ?? '';
    final onDemoCourse = params.tab != LeaderboardTab.course || params.courseId == DemoClub.courseId;
    return Stream.value(onDemoCourse
        ? DemoClub.rankings(
            scope: switch (params.tab) { LeaderboardTab.friends => 'friends', LeaderboardTab.course => 'course', LeaderboardTab.global => 'global' },
            period: switch (params.period) { TimePeriod.thisWeek => 'week', TimePeriod.thisMonth => 'month', TimePeriod.allTime => 'all' },
            net: params.scoring == ScoringType.net,
            meId: user?.id ?? DemoClub.me,
            myName: name.isEmpty ? 'You' : name,
            myHi: p?.handicap,
          )
        : const []);
  }

  return service.streamLeaderboard(
    tab: params.tab,
    period: params.period,
    scoring: params.scoring,
    currentUserId: user?.id,
    specificCourseId: params.courseId,
  );
});

/// A club's own course (id and name), for its leaderboard. Null when the
/// club hasn't linked one.
final clubCourseProvider = FutureProvider.family<({String id, String name})?, String>((ref, clubId) async {
  if (AppConfig.demoMode && clubId == DemoClub.id) return (id: DemoClub.courseId, name: DemoClub.name);
  final supabase = Supabase.instance.client;
  final club = await supabase.from('clubs').select('course_id, name').eq('id', clubId).maybeSingle();
  final courseId = club?['course_id'] as String?;
  if (courseId == null) return null;
  final course = await supabase.from('Course').select('name').eq('id', courseId).maybeSingle();
  return (id: courseId, name: (course?['name'] as String?) ?? (club?['name'] as String? ?? 'Your club'));
});
