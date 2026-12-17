import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:score_caddie/core/database/database.dart' as db;
import 'package:score_caddie/core/models/analytics_models.dart';
import 'package:score_caddie/core/models/auth_user.dart';
import 'package:score_caddie/core/providers/club_feed_provider.dart';
import 'package:score_caddie/providers/app_providers.dart';
import 'package:score_caddie/providers/streak_provider.dart';
import 'package:score_caddie/screens/profile/handicap_screen.dart';
import 'package:score_caddie/screens/profile/profile_screen.dart';

/// The screens that show the handicap trend: the handicap page's index block
/// and You's "Handicap record" tile. The maths is in handicap_trend_test; these
/// check the screens use it.

/// Rounds come from here instead of the phone's database.
class _Rounds extends db.AppDatabase {
  _Rounds(this.newestFirst) : super.forTesting(NativeDatabase.memory());
  final List<db.Round> newestFirst;

  @override
  Stream<List<db.Round>> watchAllRounds(String userId, {bool onlyForAnalytics = false}) => Stream.value(newestFirst);

  @override
  Stream<List<db.Round>> watchRecentRounds(String userId, {int limit = 5, bool onlyForAnalytics = false}) => Stream.value(newestFirst.take(limit).toList());
}

/// Rounds with these differentials, oldest first, newest first out.
List<db.Round> _rounds(List<(DateTime, double)> oldestFirst) => [
      for (final (i, (at, diff)) in oldestFirst.indexed)
        db.Round(
          id: i + 1,
          userId: 'me',
          courseId: 1,
          courseName: 'Karen Country Club',
          holesPlayed: 18,
          tee: 'white',
          totalScore: 72 + diff.round(),
          coursePar: 72,
          scoreVsPar: diff.round(),
          scoreDifferential: diff,
          notes: '',
          isSynced: true,
          useForAnalytics: true,
          source: 'manual',
          playedAt: at,
          createdAt: at,
          updatedAt: at,
        ),
    ].reversed.toList();

db.UserProfile _me() {
  final now = DateTime.now();
  return db.UserProfile(
    id: 1,
    uid: 'me',
    name: 'Wanjiku Mwangi',
    handicapOrigin: 'computed',
    isProvisional: false,
    provisionalRounds: 0,
    units: 'yards',
    themeMode: 'dark',
    privacyLevel: 'public',
    badgesJson: '[]',
    role: 'player',
    profileComplete: true,
    pfpVerified: false,
    providerStatus: 'OFFLINE',
    createdAt: now,
    updatedAt: now,
  );
}

List<Override> _overrides(List<db.Round> rounds) => [
      databaseProvider.overrideWithValue(_Rounds(rounds)),
      authStateProvider.overrideWith((ref) => Stream.value(AuthUser(id: 'me'))),
      userProfileProvider.overrideWith((ref) => Stream.value(_me())),
      last20RoundsProvider.overrideWith((ref) => Stream.value(const <RoundWithTee>[])),
      // You's other cards: nothing to show.
      advancedStatsProvider.overrideWith((ref) => Completer<AdvancedStats>().future),
      homeClubNameProvider.overrideWith((ref) => null),
      roundsProvider.overrideWith((ref) => Stream.value(const <db.Round>[])),
      streakProvider.overrideWith((ref) => const Stream.empty()),
      clubsProvider.overrideWith((ref) => Stream.value(const <db.Club>[])),
      friendsProvider.overrideWith((ref) => Stream.value(const <db.Friend>[])),
      friendRequestsProvider.overrideWith((ref) => Stream.value(const <Map<String, dynamic>>[])),
    ];

Future<void> _pump(WidgetTester tester, Widget screen, List<db.Round> rounds) async {
  tester.view.physicalSize = const Size(393, 2400) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: _overrides(rounds),
    child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => screen)])),
  ));
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  final now = DateTime.now();
  final lastMonth = DateTime(now.year, now.month - 1);
  final since = DateFormat('MMM').format(lastMonth);

  // The index went 8.0, 9.0 before last month began, then 10.0 and 14.0 in
  // it: 14.0 now, up 5.0 on the 9.0 it went into last month with (not 4.0 on
  // last month's first index), and above the 8.0 it once was.
  final upFromNine = _rounds([
    (lastMonth.subtract(const Duration(days: 40)), 20),
    (lastMonth.subtract(const Duration(days: 35)), 20),
    (lastMonth.subtract(const Duration(days: 30)), 10),
    (lastMonth.subtract(const Duration(days: 20)), 20),
    (lastMonth.add(const Duration(days: 3)), 20),
    (lastMonth.add(const Duration(days: 6)), 20),
  ]);

  // Falling every round: 16.0, 16.0, 16.0, then 14.5, below all of them.
  final falling = _rounds([for (var i = 0; i < 6; i++) (lastMonth.subtract(Duration(days: 40 - i * 5)), 20.0 - i)]);

  group('handicap page index block', () {
    testWidgets('above an earlier index: no "Your lowest yet", and "since" counts from the index going into last month', (tester) async {
      await _pump(tester, const HandicapScreen(), upFromNine);
      expect(find.text('14.0'), findsWidgets);
      expect(find.textContaining('Your lowest yet'), findsNothing);
      expect(find.text('5.0 since $since'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('below every earlier index: "Your lowest yet"', (tester) async {
      await _pump(tester, const HandicapScreen(), falling);
      expect(find.text('14.5'), findsWidgets);
      expect(find.textContaining('Your lowest yet'), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('You, Handicap record tile', () {
    // The demo season (see handicap_trend_test): 12.8 now, Low Index 12.8,
    // but the index was 12.0 in August, so not the lowest yet.
    final days = [
      DateTime(2026, 8, 3), DateTime(2026, 8, 9), DateTime(2026, 8, 15), DateTime(2026, 8, 23), DateTime(2026, 8, 29),
      DateTime(2026, 9, 5), DateTime(2026, 9, 12), DateTime(2026, 9, 21), DateTime(2026, 9, 28), DateTime(2026, 10, 5),
      DateTime(2026, 10, 10), DateTime(2026, 10, 17), DateTime(2026, 10, 25), DateTime(2026, 11, 2), DateTime(2026, 11, 8),
      DateTime(2026, 11, 16), DateTime(2026, 11, 22), DateTime(2026, 11, 30), DateTime(2026, 12, 7), DateTime(2026, 12, 12),
    ];
    const diffs = <double>[16, 24, 16, 13, 16, 18, 14, 20, 17, 15, 13, 12, 14, 20, 15, 12, 18, 14, 14, 10];
    final season = _rounds([for (final (i, d) in diffs.indexed) (days[i], d)]);

    testWidgets('above an earlier index: "low 12.8", not "lowest yet"', (tester) async {
      await _pump(tester, const ProfileScreen(), season);
      expect(find.text('Handicap record'), findsOneWidget);
      expect(find.text('low 12.8'), findsOneWidget);
      expect(find.text('lowest yet'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('below every earlier index: "lowest yet"', (tester) async {
      await _pump(tester, const ProfileScreen(), falling);
      expect(find.text('Handicap record'), findsOneWidget);
      expect(find.text('lowest yet'), findsOneWidget);
      await _unmount(tester);
    });
  });
}
