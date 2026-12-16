import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:score_caddie/core/database/database.dart' as db;
import 'package:score_caddie/core/providers/club_feed_provider.dart';
import 'package:score_caddie/providers/app_providers.dart';
import 'package:score_caddie/screens/marketplace/caddie_marketplace_screen.dart';

db.Provider _coach(String id, String name, {required double rating, required int reviews}) => db.Provider(
      id: 0,
      userId: id,
      role: 'COACH',
      name: name,
      phone: '+254 700 000 000',
      experience: 9,
      coursesJson: jsonEncode(['Karen Country Club']),
      specializationsJson: jsonEncode(['Swing']),
      availabilityJson: '{}',
      price: 3500,
      rating: rating,
      totalReviews: reviews,
      totalBookings: 0,
      totalCalls: 0,
      isAvailable: true,
      profileComplete: true,
      certificatesJson: '[]',
      hasCertification: false,
      views: 0,
      streak: 0,
      createdAt: DateTime(2025, 1, 1),
    );

db.Review _review(int id, int stars) => db.Review(id: id, providerId: 'amani', playerId: 'p$id', playerName: 'P$id', rating: stars, comment: '', createdAt: DateTime(2026, 12, 1));

void main() {
  testWidgets('the pros list shows the rating worked out from the reviews, like the coach page', (tester) async {
    // Stored: 4.9 from 38. The reviews the coach's page shows: three 5-star ones, so 5.0.
    final amani = _coach('amani', 'Amani Odhiambo', rating: 4.9, reviews: 38);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        allProvidersProvider.overrideWith((ref) => Stream.value([amani])),
        activeClubProvider.overrideWith((ref) => null),
        pendingInteractionsProvider.overrideWith((ref) => const AsyncValue.data(<db.Interaction>[])),
        providerReviewsProvider('amani').overrideWith((ref) => Stream.value([_review(1, 5), _review(2, 5), _review(3, 5)])),
      ],
      child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const CaddieMarketplaceScreen())])),
    ));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();

    expect(find.textContaining('5.0', findRichText: true), findsWidgets);
    expect(find.textContaining('4.9', findRichText: true), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'rated 5\.0 from 3 reviews')), findsOneWidget);
    semantics.dispose();
  });
}
