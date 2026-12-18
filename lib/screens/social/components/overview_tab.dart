import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/competition.dart';
import '../../../core/providers/club_feed_provider.dart';
import '../../../core/reciprocal/reciprocal_display.dart';
import '../../../core/reciprocal/reciprocal_models.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/competition_providers.dart';
import '../../../widgets/folio/fo_stat_card.dart';
import '../../../widgets/folio/folio.dart';
import '../../../widgets/top_notification.dart';
import '../../competitions/competition_detail_screen.dart' show CompetitionEntrySheet;
import '../../onboarding/ob_forms.dart' show showObSheet;
import '../../onboarding/ob_style.dart';
import 'feed_tab.dart' show clubPostImage, showClubPost;

const _onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));
const _hero = ObColor(Color(0xFF245F1D), Color(0xFF1E4A19));
const _block = ObColor(Color(0xFFEFEFF4), Color(0xFF2C2C2E));
const _strip = ObColor(Color(0x14767680), Color(0x0FFFFFFF));

/// "Stroke play", not "Stroke Play".
String _format(Competition c) {
  final l = c.formatLabel;
  return l.isEmpty ? l : l[0] + l.substring(1).toLowerCase();
}

/// "2 days ago", "Yesterday", "3 hours ago".
String clubAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} ${diff.inHours == 1 ? 'hour' : 'hours'} ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays} days ago';
  if (diff.inDays < 28) return '${diff.inDays ~/ 7} ${diff.inDays < 14 ? 'week' : 'weeks'} ago';
  return DateFormat(d.year == DateTime.now().year ? 'd MMM' : 'd MMM y').format(d);
}

/// Club → Overview: places at the club, the next event, the latest result,
/// the club's news and the clubs its members can play at reciprocal rates.
class ClubOverviewTab extends ConsumerWidget {
  const ClubOverviewTab({super.key, required this.onSeeNews});

  /// Opens the Feed section.
  final VoidCallback onSeeNews;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeClub = ref.watch(activeClubProvider);
    final memberships = ref.watch(userClubMembershipsProvider);
    final posts = ref.watch(activeClubFeedProvider).valueOrNull ?? const <ClubPost>[];
    final comps = ref.watch(competitionsForClubProvider(activeClub?.clubId ?? '')).valueOrNull ?? const <Competition>[];

    final upcoming = comps.where((c) => c.status == 'open_for_entry' || c.status == 'upcoming' || c.status == 'in_progress').toList()..sort((a, b) => a.startDate.compareTo(b.startDate));
    final open = comps.where((c) => c.status == 'open_for_entry').length;
    final done = comps.where((c) => c.status == 'completed').toList()..sort((a, b) => b.startDate.compareTo(a.startDate));
    final news = posts.where((p) => p.postType != 'competition' && p.postType != 'result').take(3).toList();
    final resultPost = posts.where((p) => p.postType == 'result').firstOrNull;
    final noClub = memberships.hasValue && activeClub == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (noClub) ...[_JoinCard(onTap: () => showJoinClubSheet(context, ref)), const SizedBox(height: 28)],
        const FoH2('At the club'),
        _Tiles(competitions: open > 0 ? '$open open for entry' : (upcoming.isEmpty ? 'Fixtures and results' : '${upcoming.length} coming up')),
        if (upcoming.firstOrNull case final next?) ...[const SizedBox(height: 28), _NextEvent(next)],
        if (done.firstOrNull case final last?) ...[const SizedBox(height: 28), _LatestResult(last)] else if (resultPost != null) ...[
          const SizedBox(height: 28),
          const FoH2('Latest result'),
          _NewsCard(resultPost, club: activeClub?.clubName ?? ''),
        ],
        if (news.isNotEmpty) ...[
          const SizedBox(height: 28),
          _H2Link('Club news', link: 'See all', onTap: onSeeNews),
          for (var i = 0; i < news.length; i++) ...[if (i > 0) const SizedBox(height: 10), _NewsCard(news[i], club: activeClub?.clubName ?? '')],
        ],
        if (activeClub != null && activeClub.status == 'active') _ReciprocalClubs(club: activeClub),
      ],
    );
  }
}

/// The club's reciprocal partners: what its members pay there, how often
/// they can go and how far it is. Tapping one books a tee time there.
class _ReciprocalClubs extends ConsumerWidget {
  const _ReciprocalClubs({required this.club});
  final UserClubMembership club;

  static String _km(double km) => km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partners = ref.watch(reciprocalPartnersProvider(club.clubId)).valueOrNull ?? const <ReciprocalPartner>[];
    if (partners.isEmpty) return const SizedBox.shrink();
    final on = partners.where((p) => p.onPlatform).toList();
    final off = partners.where((p) => !p.onPlatform).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 28),
      const FoH2('Reciprocal clubs'),
      FoList([
        for (final p in on)
          FoRow(
            p.name,
            leading: FoCrest(p.name, size: 40, radius: 11, logoUrl: p.logoUrl),
            subtitle: [
              if (p.terms != null) ReciprocalText.kes(p.terms!.fee18),
              if (p.terms != null) ?ReciprocalText.cap(p.terms!),
              if (p.distanceKm != null) _km(p.distanceKm!),
            ].join(' · '),
            semanticLabel: '${p.name}, reciprocal partner${p.terms == null ? '' : ', ${ReciprocalText.kes(p.terms!.fee18)}'}. Book a tee time',
            onTap: () => context.push('/book-tee-time', extra: {'courseName': p.name}),
          ),
        for (final p in off)
          FoRow(
            p.name,
            leading: FoCrest(p.name, size: 40, radius: 11, logoUrl: p.logoUrl),
            subtitle: [?p.location, 'Not on ScoreCaddie'].join(' · '),
            semanticLabel: '${p.name}, ${p.location ?? ''}, not on ScoreCaddie. ${p.notes ?? ''}',
          ),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(
          [
            '${club.clubName} members play these clubs at the reciprocal rate; book in the app and your pass comes with the tee time.',
            for (final p in off)
              if (p.notes != null && p.notes!.isNotEmpty) 'At ${p.name}: ${p.notes![0].toLowerCase()}${p.notes!.substring(1)}${p.notes!.endsWith('.') ? '' : '.'}',
          ].join(' '),
          style: Fo.t(13, color: Fo.sec, height: 18 / 13),
        ),
      ),
    ]);
  }
}

class _H2Link extends StatelessWidget {
  const _H2Link(this.text, {required this.link, required this.onTap});
  final String text, link;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: Semantics(header: true, child: Text(text, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
        Semantics(
          button: true,
          label: link,
          excludeSemantics: true,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: Text(link, style: Fo.t(17, color: Fo.green))),
        ),
      ],
    ),
  );
}

class _JoinCard extends StatelessWidget {
  const _JoinCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Join your club', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
        const SizedBox(height: 2),
        Text('See its events, results and news, and enter competitions. The club confirms you first.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 14),
        FoPill(label: 'Find your club', icon: LucideIcons.search, height: 44, fontSize: 15, background: Fo.green, foreground: _onAccent, onTap: onTap),
      ],
    ),
  );
}

// ── At the club ───────────────────────────────────────────────────────────

class _Tiles extends StatelessWidget {
  const _Tiles({required this.competitions});
  final String competitions;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      (LucideIcons.trophy, const Color(0xFFFF6B86), const Color(0xFFE5304F), 'Competitions', competitions, '/competitions-list'),
      (LucideIcons.users, const Color(0xFF45C6DC), const Color(0xFF178EA4), 'Pros', 'Caddies and coaches', '/pros'),
      (LucideIcons.utensils, const Color(0xFFFFAA33), const Color(0xFFEE7A00), 'Restaurant', 'Menu and tables', '/restaurant'),
      (LucideIcons.chartColumn, const Color(0xFF8583F2), const Color(0xFF4D4AC8), 'Leaderboard', 'Club, friends and Kenya', '/leaderboard'),
    ];
    Widget tile(int i) {
      final (icon, a, b, title, sub, route) = tiles[i];
      return Semantics(
        button: true,
        label: '$title, $sub',
        excludeSemantics: true,
        child: FoPress(
          onTap: () => context.push(route),
          child: Container(
            height: 120,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(begin: const Alignment(-.34, -.94), end: const Alignment(.34, .94), colors: [a, b]),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 28, color: Colors.white),
                    const Spacer(),
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .24), shape: BoxShape.circle),
                      child: const Icon(LucideIcons.chevronRight, size: 16, color: Colors.white),
                    ),
                  ],
                ),
                const Spacer(),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, color: Colors.white, height: 22 / 17)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Colors.white.withValues(alpha: .88), height: 18 / 13)),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (var r = 0; r < 2; r++) ...[
          if (r > 0) const SizedBox(height: 10),
          Row(children: [Expanded(child: tile(r * 2)), const SizedBox(width: 10), Expanded(child: tile(r * 2 + 1))]),
        ],
      ],
    );
  }
}

// ── Next event ────────────────────────────────────────────────────────────

class _NextEvent extends ConsumerWidget {
  const _NextEvent(this.c);
  final Competition c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myEntryProvider(c.id)).valueOrNull;
    final canEnter = c.isOpenForEntry && mine == null;
    final white82 = Colors.white.withValues(alpha: .82);
    final t = c.startDate;
    final line = [_format(c), if (t.hour != 0 || t.minute != 0) 'Starts ${DateFormat('HH:mm').format(t)}', if (c.isInProgress) 'Under way'].join(' · ');
    final close = c.isOpenForEntry && c.entryDeadline != null ? 'entries close ${DateFormat('EEE HH:mm').format(c.entryDeadline!)}' : null;
    final entered = mine != null ? 'You’re entered' : null;

    Widget button(String label, {required bool primary, required VoidCallback onTap}) => Expanded(
      child: FoPress(
        onTap: onTap,
        label: label,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: primary ? Colors.white : Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(25)),
          child: Text(label, style: Fo.t(17, weight: FontWeight.w600, color: primary ? _hero : Colors.white)),
        ),
      ),
    );

    return Semantics(
      container: true,
      label: 'Next club event',
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: _hero, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text('Next club event', style: Fo.t(15, weight: FontWeight.w600, color: white82, height: 20 / 15))),
                Text(DateFormat('EEE d MMM').format(t), style: Fo.t(13, color: Colors.white.withValues(alpha: .7), height: 18 / 13)),
              ],
            ),
            const SizedBox(height: 4),
            Text(c.name, style: Fo.t(34, weight: FontWeight.w700, color: Colors.white, height: 41 / 34, spacing: -0.4)),
            Text(line, style: Fo.t(15, color: white82, height: 20 / 15)),
            if (c.entryCount != null) ...[
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('${c.entryCount}', style: Fo.t(34, weight: FontWeight.w700, color: Colors.white, height: 41 / 34)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(['entered', ?close].join(' · '), style: Fo.t(15, color: white82, height: 20 / 15))),
                ],
              ),
            ],
            if (entered != null) ...[const SizedBox(height: 4), Text(entered, style: Fo.t(15, weight: FontWeight.w600, color: Colors.white, height: 20 / 15))],
            const SizedBox(height: 16),
            Row(
              children: [
                if (canEnter) ...[
                  button(
                    'Enter',
                    primary: true,
                    onTap: () => showObSheet(context, (_) => CompetitionEntrySheet(competition: c, profile: ref.read(userProfileProvider).valueOrNull)),
                  ),
                  const SizedBox(width: 10),
                ],
                button('Details', primary: !canEnter, onTap: () => context.push('/competitions/${c.id}')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Latest result ─────────────────────────────────────────────────────────

class _LatestResult extends ConsumerWidget {
  const _LatestResult(this.c);
  final Competition c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = (ref.watch(leaderboardProvider(c.id)).valueOrNull ?? const <LeaderboardRow>[]).where((r) => r.position != null && r.resultStatus == 'active').toList()
      ..sort((a, b) => a.position!.compareTo(b.position!));
    if (rows.isEmpty) return const SizedBox.shrink();
    final me = ref.watch(authStateProvider).valueOrNull?.uid;
    final points = c.competitionType == 'stableford';
    String score(LeaderboardRow r) => points ? '${r.stablefordPoints ?? '—'} pts' : (r.netScore == null ? '—' : 'Net ${r.netScore!.round()}');
    String name(LeaderboardRow r) => r.playerId == me ? 'You' : (r.fullName?.trim().isNotEmpty == true ? r.fullName!.trim() : 'Player');

    final top = rows.take(3).toList();
    final rest = rows.skip(3).take(2).toList();
    final mine = rows.where((r) => r.playerId == me).firstOrNull;
    if (mine != null && !top.contains(mine) && !rest.contains(mine)) rest.add(mine);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _H2Link('Latest result', link: 'Full results', onTap: () => context.push('/competitions/${c.id}')),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20)),
                    const SizedBox(height: 1),
                    Text('${DateFormat('EEE d MMM').format(c.startDate)} · ${rows.length} ${rows.length == 1 ? 'player' : 'players'} · ${_format(c)}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                label: [for (final r in top) '${_ordinal(r.position!)} ${name(r)}, ${score(r).toLowerCase()}'].join(', '),
                excludeSemantics: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, slot) in [1, 0, 2].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: slot < top.length ? _Step(row: top[slot], name: name(top[slot]), score: score(top[slot])) : const SizedBox()),
                    ],
                  ],
                ),
              ),
              if (rest.isNotEmpty) const SizedBox(height: 8),
              for (final r in rest)
                Semantics(
                  label: '${_ordinal(r.position!)} ${name(r)}, ${score(r).toLowerCase()}',
                  excludeSemantics: true,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(color: r.playerId == me ? Fo.tint : null, borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        SizedBox(width: 26, child: Text('${r.position}', style: Fo.t(15, weight: FontWeight.w600, color: Fo.sec, height: 20 / 15))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: r.playerId == me ? FontWeight.w600 : FontWeight.w400, height: 22 / 17)),
                              Text(
                                [if (r.grossScore != null) 'Gross ${r.grossScore}', if (r.playingHandicap != null) 'HC ${r.playingHandicap!.round()}'].join(' · '),
                                style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                              ),
                            ],
                          ),
                        ),
                        Text(points ? '${r.stablefordPoints ?? '—'}' : (r.netScore?.round().toString() ?? '—'), style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static String _ordinal(int n) => '$n${n % 100 >= 11 && n % 100 <= 13 ? 'th' : switch (n % 10) {
        1 => 'st',
        2 => 'nd',
        3 => 'rd',
        _ => 'th',
      }}';
}

/// One step of the podium: initials, first name, score and the block.
class _Step extends StatelessWidget {
  const _Step({required this.row, required this.name, required this.score});
  final LeaderboardRow row;
  final String name, score;

  @override
  Widget build(BuildContext context) {
    final first = row.position == 1;
    final av = first ? 56.0 : 44.0;
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = name == 'You' ? 'You' : words.take(2).map((w) => w[0].toUpperCase()).join();
    return Column(
      children: [
        Container(
          width: av,
          height: av,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: first ? Fo.green : Fo.tint, shape: BoxShape.circle),
          child: Text(initials, style: Fo.t(first ? 18 : 15, weight: FontWeight.w700, color: first ? _onAccent : Fo.green)),
        ),
        const SizedBox(height: 6),
        Text(words.isEmpty ? name : words.first, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
        Text(score, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        const SizedBox(height: 6),
        Container(
          height: switch (row.position) { 1 => 78.0, 2 => 56.0, _ => 40.0 },
          alignment: Alignment.topCenter,
          padding: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: first ? Fo.green : _block,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14), bottom: Radius.circular(6)),
          ),
          child: Text('${row.position}', style: Fo.t(22, weight: FontWeight.w700, color: first ? _onAccent : Fo.sec, height: 28 / 22)),
        ),
      ],
    );
  }
}

// ── News ──────────────────────────────────────────────────────────────────

class _NewsCard extends StatelessWidget {
  const _NewsCard(this.p, {required this.club});
  final ClubPost p;
  final String club;

  @override
  Widget build(BuildContext context) {
    final img = p.imageUrl;
    return Semantics(
      button: true,
      label: '${p.authorName}: ${p.title}, ${clubAgo(p.createdAt)}',
      excludeSemantics: true,
      child: FoPress(
        onTap: () => showClubPost(context, p, club: club),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: ColoredBox(
            color: Ob.cardFill,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 34,
                  color: _strip,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      FoCrest(club, size: 20, radius: 5),
                      const SizedBox(width: 8),
                      Expanded(child: Text(p.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15))),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(club.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, weight: FontWeight.w700, color: Fo.sec, height: 16 / 12, spacing: 1.6)),
                            const SizedBox(height: 4),
                            Text(p.title, maxLines: 4, overflow: TextOverflow.ellipsis, style: Fo.t(20, weight: FontWeight.w600, height: 24 / 20, spacing: -0.2)),
                          ],
                        ),
                      ),
                      if (img != null && img.isNotEmpty) ...[
                        const SizedBox(width: 14),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: clubPostImage(img, width: 112, height: 112),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      Expanded(child: Text(clubAgo(p.createdAt), style: Fo.t(13, color: Fo.sec, height: 18 / 13))),
                      Icon(LucideIcons.ellipsis, size: 22, color: Fo.sec),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Joining and switching clubs ───────────────────────────────────────────

/// Clubs on ScoreCaddie you can ask to join. The club confirms you.
void showJoinClubSheet(BuildContext context, WidgetRef ref) {
  final existing = {for (final m in ref.read(userClubMembershipsProvider).valueOrNull ?? const <UserClubMembership>[]) m.clubId};
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final available = ref.watch(availableClubsProvider);
        final clubs = (available.valueOrNull ?? const <Map<String, dynamic>>[]).where((c) => !existing.contains(c['id'])).toList();
        return FoSheet(
          title: 'Join a club',
          subtitle: 'The club confirms your membership before you’re in.',
          children: [
            if (available.isLoading)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator.adaptive()))
            else if (available.hasError)
              Text('Couldn’t load clubs. Check your connection and try again.', style: Fo.t(15, color: Fo.sec, height: 20 / 15))
            else if (clubs.isEmpty)
              Text('You’re in every club on ScoreCaddie.', style: Fo.t(15, color: Fo.sec, height: 20 / 15))
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: Fo.sheetCard,
                  child: Column(
                    children: [
                      for (var i = 0; i < clubs.length; i++)
                        _ClubRow(
                          name: (clubs[i]['name'] as String?) ?? 'Club',
                          sub: clubs[i]['location'] as String?,
                          last: i == clubs.length - 1,
                          trailing: Text('Ask to join', style: Fo.t(17, color: Fo.green)),
                          onTap: () => _request(context, sheet, ref, clubs[i], first: existing.isEmpty),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

Future<void> _request(BuildContext context, BuildContext sheet, WidgetRef ref, Map<String, dynamic> club, {required bool first}) async {
  final name = (club['name'] as String?) ?? 'the club';
  try {
    final supabase = Supabase.instance.client;
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return;
    await supabase.from('player_club_memberships').insert({'player_id': userId, 'club_id': club['id'], 'status': 'pending', 'is_home_club': first});
    if (sheet.mounted) Navigator.pop(sheet);
    if (context.mounted) TopNotification.showSuccess(context, 'Request sent to $name. The club will confirm it shortly.');
    ref.invalidate(userClubMembershipsProvider);
  } catch (e) {
    if (context.mounted) TopNotification.showError(context, 'Couldn’t send the request. Check your connection and try again.');
  }
}

/// Your clubs, to pick the one the Club tab shows, and a way to join another.
void showClubSwitcher(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final memberships = ref.watch(userClubMembershipsProvider).valueOrNull ?? const <UserClubMembership>[];
        final activeId = ref.watch(activeClubProvider)?.clubId;
        return FoSheet(
          title: 'Your clubs',
          subtitle: memberships.isEmpty ? 'You’re not in a club yet.' : 'Pick the club this tab shows.',
          footer: FoPill(
            label: 'Join another club',
            icon: LucideIcons.plus,
            background: Fo.fill,
            foreground: Fo.green,
            onTap: () {
              Navigator.pop(sheet);
              showJoinClubSheet(context, ref);
            },
          ),
          children: [
            if (memberships.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: Fo.sheetCard,
                  child: Column(
                    children: [
                      for (var i = 0; i < memberships.length; i++)
                        Builder(
                          builder: (_) {
                            final m = memberships[i];
                            final pending = m.status == 'pending';
                            return _ClubRow(
                              name: m.clubName,
                              sub: pending ? 'Waiting for the club' : (m.isHomeClub ? 'Home club' : null),
                              last: i == memberships.length - 1,
                              trailing: m.clubId == activeId ? Icon(LucideIcons.check, size: 20, color: Fo.green) : null,
                              onTap: () {
                                ref.read(activeClubIdProvider.notifier).state = m.clubId;
                                Navigator.pop(sheet);
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _ClubRow extends StatelessWidget {
  const _ClubRow({required this.name, this.sub, required this.last, this.trailing, required this.onTap});
  final String name;
  final String? sub;
  final bool last;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: [name, ?sub].join(', '),
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            FoCrest(name, size: 36, radius: 10),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                          if (sub != null && sub!.isNotEmpty) Text(sub!, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The four Club sections on frosted glass, for the photo.
class ClubSections extends StatelessWidget {
  const ClubSections({super.key, required this.selected, required this.onChanged});
  final String selected;
  final ValueChanged<String> onChanged;

  static const _glass = ObColor(Color(0xC7FFFFFF), Color(0xB81C1C1E));
  static const _sel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
  static const _selFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));
  static const options = [('overview', 'Overview'), ('feed', 'Feed'), ('events', 'Events'), ('members', 'Members')];

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
      child: Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        color: _glass,
        child: Row(
          children: [
            for (final (id, label) in options)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: id == selected,
                  label: label,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(id),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: id == selected ? _sel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                      child: Text(label, style: Fo.t(15, weight: id == selected ? FontWeight.w600 : FontWeight.w500, color: id == selected ? _selFg : null)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
