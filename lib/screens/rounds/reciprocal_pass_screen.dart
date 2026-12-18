import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/providers/club_feed_provider.dart';
import '../../core/reciprocal/reciprocal_display.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/reciprocal_pass.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// One reciprocal pass, full size, to show at the partner club's shop.
class ReciprocalPassScreen extends ConsumerWidget {
  const ReciprocalPassScreen({super.key, required this.passId});
  final String passId;

  static const _destructive = ObColor(Color(0xFFDC2626), Color(0xFFFF453A));

  static String _type(String? t) => switch (t) {
    'social' => 'Social member',
    'junior' => 'Junior member',
    'guest' => 'Guest member',
    'honorary' => 'Honorary member',
    _ => 'Full member',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myReciprocalPassesProvider);
    final pass = async.valueOrNull?.where((p) => p.id == passId).firstOrNull;
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final name = (profile?.name.trim().isNotEmpty ?? false) ? profile!.name.trim() : 'Golfer';
    final home = (ref.watch(userClubMembershipsProvider).valueOrNull ?? const <UserClubMembership>[]).where((m) => m.clubId == pass?.homeClubId).firstOrNull;
    final partners = ref.watch(reciprocalPartnersProvider(null)).valueOrNull ?? const [];
    final terms = partners.where((x) => x.clubId == pass?.hostClubId).firstOrNull?.terms;
    final live = pass?.isLive(DateTime.now()) ?? false;

    return FoPage(
      onRefresh: () async => ref.invalidate(myReciprocalPassesProvider),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Reciprocal pass',
                  style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4),
                ),
              ),
              Text(
                pass == null ? ' ' : (pass.isApproved && live ? 'Show it at the ${pass.hostClubName ?? 'partner club'} pro shop' : 'For ${DateFormat('EEEE d MMMM').format(pass.playDate)}'),
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (pass == null)
          async.isLoading
              ? const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CupertinoActivityIndicator()),
                )
              : Text('This pass isn’t on your account any more.', style: Fo.t(15, color: Fo.sec))
        else ...[
          ReciprocalPassCard(pass: pass, playerName: name, membershipLabel: _type(home?.membershipType), certificateRule: terms?.certificateRequired),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'The reciprocal fee covers your green fee. Caddies are paid at the shop as usual.'
              '${terms?.guestsAllowed == true ? ' Guests you bring pay visitor rates.' : ''}',
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ),
          if (live) ...[
            const SizedBox(height: 28),
            FoPill(
              label: 'Cancel pass',
              background: Fo.fill,
              foreground: _destructive,
              onTap: () async {
                try {
                  await ref.read(reciprocalRepositoryProvider).cancelPass(pass.id);
                  refreshReciprocal(ref.invalidate);
                  if (context.mounted) TopNotification.showSuccess(context, 'Pass cancelled. The visit doesn’t count.');
                } catch (e) {
                  if (context.mounted) TopNotification.showError(context, ReciprocalText.reason(null));
                }
              },
            ),
          ],
        ],
      ],
    );
  }
}
