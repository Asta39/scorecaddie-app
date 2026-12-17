import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../core/demo/demo_club.dart';
import '../core/reciprocal/reciprocal_display.dart';
import '../core/reciprocal/reciprocal_models.dart';
import '../core/reciprocal/reciprocal_repository.dart';
import 'auth_providers.dart';
import 'handicap_provider.dart';

/// One demo repository for the whole run, so passes made in the booking
/// sheet show up in My tee times and on the member card.
final DemoReciprocalRepository demoReciprocal = DemoReciprocalRepository(homeClubId: DemoClub.id, homeClubName: DemoClub.name);

final reciprocalRepositoryProvider = Provider<ReciprocalRepository>((ref) {
  if (!AppConfig.demoMode) return SupabaseReciprocalRepository(Supabase.instance.client);
  // The pass carries the index the player has now.
  demoReciprocal.handicapIndex = ref.watch(handicapProvider).valueOrNull?.currentIndex ?? ref.watch(userProfileProvider).valueOrNull?.handicap;
  return demoReciprocal;
});

/// Partners of a club (null: the player's home club). Empty when the server
/// doesn't have reciprocal play yet or can't be reached.
final reciprocalPartnersProvider = FutureProvider.autoDispose.family<List<ReciprocalPartner>, String?>((ref, clubId) async {
  try {
    return await ref.watch(reciprocalRepositoryProvider).partners(clubId: clubId);
  } catch (e) {
    debugPrint('Reciprocal partners: $e');
    return const [];
  }
});

/// The home club's partner that plays a course, if any.
final reciprocalPartnerForCourseProvider = Provider.autoDispose.family<ReciprocalPartner?, ({String? courseId, String courseName})>((ref, c) {
  final partners = ref.watch(reciprocalPartnersProvider(null)).valueOrNull ?? const [];
  return partnerForCourse(partners, courseId: c.courseId, courseName: c.courseName);
});

typedef EligibilityKey = ({String hostClubId, DateTime day, int holes});

/// Whether the player can play a partner on a day; null if it couldn't be asked.
final reciprocalEligibilityProvider = FutureProvider.autoDispose.family<ReciprocalEligibility?, EligibilityKey>((ref, k) async {
  try {
    return await ref.watch(reciprocalRepositoryProvider).eligibility(k.hostClubId, k.day, holes: k.holes);
  } catch (e) {
    debugPrint('Reciprocal eligibility: $e');
    return null;
  }
});

/// The partner line for a course today: the fee and visits left, or the
/// reason the rate doesn't apply. Null for courses that aren't partners.
final reciprocalCourseLineProvider = Provider.autoDispose.family<String?, ({String? courseId, String courseName})>((ref, c) {
  final partner = ref.watch(reciprocalPartnerForCourseProvider(c));
  if (partner == null) return null;
  final now = DateTime.now();
  final e = ref.watch(reciprocalEligibilityProvider((hostClubId: partner.clubId!, day: DateTime(now.year, now.month, now.day), holes: 18))).valueOrNull;
  return e == null ? null : ReciprocalText.partnerLine(e);
});

final myReciprocalPassesProvider = FutureProvider.autoDispose<List<ReciprocalPass>>((ref) async {
  try {
    return await ref.watch(reciprocalRepositoryProvider).myPasses();
  } catch (e) {
    debugPrint('Reciprocal passes: $e');
    return const [];
  }
});

/// After a pass is issued or cancelled the lists, lines and caps change.
/// Pass `ref.invalidate`.
void refreshReciprocal(void Function(ProviderOrFamily) invalidate) {
  invalidate(myReciprocalPassesProvider);
  invalidate(reciprocalEligibilityProvider);
  invalidate(reciprocalPartnersProvider);
}
