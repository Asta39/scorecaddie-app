import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:score_caddie/core/database/database.dart' as db;
import 'package:score_caddie/core/providers/club_feed_provider.dart';
import 'package:score_caddie/providers/app_providers.dart';
import 'package:score_caddie/screens/marketplace/caddie_marketplace_screen.dart';

db.Provider _coach(String id, String name) => db.Provider(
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
      rating: 4.9,
      totalReviews: 38,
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

db.Review _review(int id, String pro, int stars) =>
    db.Review(id: id, providerId: pro, playerId: 'p$id', playerName: 'P$id', rating: stars, comment: '', createdAt: DateTime(2026, 12, 1));

void main() {
  testWidgets('the pros list rates every row from one batched query, not a realtime stream per row', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        allProvidersProvider.overrideWith((ref) => Stream.value([_coach('amani', 'Amani Odhiambo'), _coach('baraka', 'Baraka Mwangi')])),
        activeClubProvider.overrideWith((ref) => null),
        pendingInteractionsProvider.overrideWith((ref) => const AsyncValue.data(<db.Interaction>[])),
        listedProReviewsProvider.overrideWith((ref) async => {
              'amani': [_review(1, 'amani', 5), _review(2, 'amani', 5), _review(3, 'amani', 5)],
              'baraka': [_review(4, 'baraka', 4), _review(5, 'baraka', 4)],
            }),
        for (final id in ['amani', 'baraka'])
          providerReviewsProvider(id).overrideWith((ref) {
            opened.add(id);
            return Stream.value(const <db.Review>[]);
          }),
      ],
      child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const CaddieMarketplaceScreen())])),
    ));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();

    expect(opened, isEmpty, reason: 'rows must not open a realtime review stream each');
    expect(find.bySemanticsLabel(RegExp(r'Amani Odhiambo.*rated 5\.0 from 3 reviews')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'Baraka Mwangi.*rated 4\.0 from 2 reviews')), findsOneWidget);
    semantics.dispose();
  });
}
