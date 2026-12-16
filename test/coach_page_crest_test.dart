import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:score_caddie/core/database/database.dart' as db;
import 'package:score_caddie/core/models/coaching_model.dart';
import 'package:score_caddie/providers/app_providers.dart';
import 'package:score_caddie/screens/marketplace/provider_preview_screen.dart';
import 'package:score_caddie/widgets/folio/folio.dart';

void main() {
  testWidgets("a coach's page shows the club's crest next to where they coach, not a map pin", (tester) async {
    final coach = db.Provider(
      id: 0,
      userId: 'c1',
      role: 'COACH',
      name: 'Amani Odhiambo',
      phone: '+254 700 000 000',
      experience: 9,
      coursesJson: jsonEncode(['Karen Country Club']),
      specializationsJson: jsonEncode(['Swing']),
      availabilityJson: '{}',
      price: 3500,
      rating: 0,
      totalReviews: 0,
      totalBookings: 0,
      totalCalls: 0,
      isAvailable: true,
      profileComplete: true,
      certificatesJson: '[]',
      hasCertification: false,
      coachingLocation: 'Karen Country Club',
      views: 0,
      streak: 0,
      createdAt: DateTime(2025, 1, 1),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        specificProviderProvider('c1').overrideWith((ref) => Stream.value(coach)),
        providerReviewsProvider('c1').overrideWith((ref) => Stream.value(const <db.Review>[])),
        providerSessionsProvider('c1').overrideWith((ref) async => const <CoachingSession>[]),
        playerEnrollmentsProvider.overrideWith((ref) async => const <Map<String, dynamic>>[]),
      ],
      child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const ProviderPreviewScreen(providerUserId: 'c1'))])),
    ));
    await tester.pump(const Duration(milliseconds: 500));

    final crest = find.byWidgetPredicate((w) => w is FoCrest && w.clubName == 'Karen Country Club');
    expect(crest, findsWidgets);
    expect(find.byIcon(LucideIcons.mapPin), findsNothing);
  });
}
