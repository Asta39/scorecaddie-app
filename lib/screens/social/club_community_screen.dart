import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/providers/club_feed_provider.dart';
import '../../core/providers/club_reactions_provider.dart';
import '../../providers/competition_providers.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import 'components/events_tab.dart';
import 'components/feed_tab.dart';
import 'components/members_tab.dart';
import 'components/overview_tab.dart';

/// The Club tab: your club on a photo with the section switch, then
/// Overview, Feed, Events or Members.
class ClubCommunityScreen extends ConsumerStatefulWidget {
  const ClubCommunityScreen({super.key});

  @override
  ConsumerState<ClubCommunityScreen> createState() => _ClubCommunityScreenState();
}

class _ClubCommunityScreenState extends ConsumerState<ClubCommunityScreen> {
  static const _banner = 'assets/images/club-banner.webp';
  String _tab = 'overview';

  @override
  Widget build(BuildContext context) {
    final memberships = ref.watch(userClubMembershipsProvider);
    final active = ref.watch(activeClubProvider);
    return FoPhotoPage(
      banner: _banner,
      tail: 60,
      gap: 20,
      stripLead: 100,
      onRefresh: () async {
        ref.invalidate(userClubMembershipsProvider);
        ref.invalidate(activeClubFeedProvider);
        ref.invalidate(clubReactionsProvider);
        ref.invalidate(activeClubMembersListProvider);
        if (active != null) ref.invalidate(competitionsForClubProvider(active.clubId));
        await ref.read(userClubMembershipsProvider.future).catchError((_) => const <UserClubMembership>[]);
      },
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          const SizedBox(height: 28),
          _club(active, loading: memberships.isLoading && !memberships.hasValue, failed: memberships.hasError && !memberships.hasValue),
          const SizedBox(height: 96),
          ClubSections(selected: _tab, onChanged: (t) => setState(() => _tab = t)),
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: switch (_tab) {
            'feed' => const ClubFeedTab(),
            'events' => const ClubEventsTab(),
            'members' => const ClubMembersTab(),
            _ => ClubOverviewTab(onSeeNews: () => setState(() => _tab = 'feed')),
          },
        ),
      ],
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text('Club', style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -0.4, shadows: Fo.photoShadow)),
          ),
        ),
        FoPress(
          onTap: () => showClubSwitcher(context, ref),
          label: 'Switch club',
          child: FoGlassCircle(child: Icon(LucideIcons.arrowRightLeft, size: 20, color: Ob.cream)),
        ),
      ],
    ),
  );

  /// Your club: name, where it is and how many members.
  Widget _club(UserClubMembership? c, {required bool loading, required bool failed}) {
    final white = Fo.onPhotoA(.92);
    final members = ref.watch(activeClubMembersListProvider).valueOrNull?.where((m) => m.status == 'active').length ?? 0;
    final location = (ref.watch(availableClubsProvider).valueOrNull ?? const <Map<String, dynamic>>[]).where((x) => x['id'] == c?.clubId).firstOrNull?['location'] as String?;
    final (label, name, sub) = switch (c) {
      _ when loading => ('Your club', ' ', ' '),
      null when failed => ('Your club', 'Can’t reach your club', 'Check your connection and pull to try again'),
      null => ('No club yet', 'Find your club', 'Ask to join and the club confirms you'),
      final c when c.status == 'pending' => ('Waiting for the club', c.clubName, 'They confirm your membership before you’re in'),
      final c => (
        c.isHomeClub ? 'Your home club' : 'Your club',
        c.clubName,
        [if (location != null && location.trim().isNotEmpty) location.trim(), if (members > 0) '$members ${members == 1 ? 'member' : 'members'}'].join(' · '),
      ),
    };
    return Semantics(
      label: [label, name, sub].where((x) => x.trim().isNotEmpty).join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
            const SizedBox(height: 2),
            Text(name, style: Fo.t(30, weight: FontWeight.w700, color: Fo.onPhoto, height: 36 / 30, spacing: -0.4, shadows: Fo.photoShadow)),
            const SizedBox(height: 2),
            Text(sub, style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
          ],
        ),
      ),
    );
  }
}
