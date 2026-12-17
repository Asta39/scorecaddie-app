import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:score_caddie/core/database/database.dart' as db;
import 'package:score_caddie/core/models/coaching_model.dart';
import 'package:score_caddie/core/services/notification_service.dart';
import 'package:score_caddie/providers/app_providers.dart';
import 'package:score_caddie/screens/provider/coach_dashboard_screen.dart';
import 'package:score_caddie/screens/provider/coach_you_screen.dart';

final _now = DateTime(2026, 12, 17, 9, 41);

db.UserProfile _coach() => db.UserProfile(
      id: 1,
      uid: 'c1',
      name: 'Njeri Kamau',
      handicapOrigin: 'manual',
      isProvisional: false,
      provisionalRounds: 0,
      units: 'yards',
      themeMode: 'dark',
      privacyLevel: 'public',
      badgesJson: '[]',
      role: 'coach',
      profileComplete: true,
      pfpVerified: false,
      providerStatus: 'AVAILABLE',
      createdAt: _now,
      updatedAt: _now,
    );

// A coach who just joined: the server's placeholder 5.0, no reviews.
db.Provider _newProvider() => db.Provider(
      id: 0,
      userId: 'c1',
      role: 'COACH',
      name: 'Njeri Kamau',
      phone: '+254 700 000 000',
      experience: 3,
      coursesJson: jsonEncode(['Karen Country Club']),
      specializationsJson: jsonEncode(['Swing']),
      availabilityJson: '{}',
      price: 3500,
      rating: 5.0,
      totalReviews: 0,
      totalBookings: 0,
      totalCalls: 0,
      isAvailable: true,
      profileComplete: true,
      certificatesJson: '[]',
      hasCertification: false,
      views: 0,
      streak: 0,
      createdAt: _now,
    );

List<Override> get _overrides => [
      userProfileProvider.overrideWith((ref) => Stream.value(_coach())),
      currentProviderProvider.overrideWith((ref) => Stream.value(_newProvider())),
      coachProfileStatsProvider.overrideWith((ref) async => {'rating': 5.0, 'views': 0, 'students': 0, 'activity': 0}),
      coachRealtimeProfileProvider.overrideWith((ref) => Stream.value(<String, dynamic>{'rating': 5.0, 'views': 0, 'totalReviews': 0})),
      coachRevenueBreakdownProvider.overrideWith((ref) async => <String, double>{}),
      coachSessionsProvider.overrideWith((ref) async => const <CoachingSession>[]),
      coachStudentsProvider.overrideWith((ref) async => const <Map<String, dynamic>>[]),
      hasUnreadProvider.overrideWith((ref) => Stream.value(false)),
      providerReviewsProvider('c1').overrideWith((ref) => Stream.value(const <db.Review>[])),
    ];

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(393, 1600) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(overrides: _overrides, child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => screen)]))));
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  testWidgets('a new coach with no reviews sees no rating on You, not an unearned 5.0', (tester) async {
    await _pump(tester, CoachYouScreen(profile: _coach(), onPickPhoto: () {}));
    expect(find.textContaining('5.0'), findsNothing);
    expect(find.text('No reviews yet'), findsWidgets);
    await _unmount(tester);
  });

  testWidgets('a new coach with no reviews sees no rating on Today, not an unearned 5.0', (tester) async {
    await _pump(tester, const CoachDashboardScreen());
    expect(find.textContaining('5.0'), findsNothing);
    expect(find.text('Rating'), findsNothing);
    await _unmount(tester);
  });
}
