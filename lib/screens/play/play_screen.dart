import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/providers/club_feed_provider.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// The Play tab, as on the design canvas (Player · Play): a course photo under
/// the title, a quick restart at your home club, four ways to get a game, then
/// practice and your recent rounds.
class PlayScreen extends ConsumerWidget {
  const PlayScreen({super.key});

  /// Brand green as a soft fill (light 11%, dark 18%), for secondary buttons.
  static const _tint = ObColor(Color(0x1C2E7D1F), Color(0x2E6BBF3A));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final homeClub = ref.watch(homeClubNameProvider);
    final rounds = ref.watch(roundsProvider).valueOrNull ?? const <db.Round>[];
    final bookings = ref.watch(casualTeeTimeBookingsProvider).valueOrNull ?? const <CasualTeeTimeBooking>[];

    // Your home club and the last round you played there.
    final homeId = profile?.homeCourseId;
    db.Round? lastHome;
    for (final r in rounds) {
      if ((homeId != null && r.courseId == homeId) || (homeClub != null && r.courseName == homeClub)) {
        lastHome = r;
        break;
      }
    }
    final homeCourseId = homeId ?? lastHome?.courseId;

    return FoPhotoPage(
      banner: 'assets/images/play-banner.webp',
      fullScrim: false,
      tail: 196,
      fade: 210,
      gap: 0,
      hero: const FoPhotoTitle('Play'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 42),
            _startRound(context, homeClub, homeCourseId, lastHome),
            const SizedBox(height: 28),
            _tiles(context, homeClub, bookings),
            const SizedBox(height: 28),
            _header('Practice'),
            FoList([
              FoRow('Range session', tone: FoTone.green, icon: LucideIcons.target, subtitle: 'Log balls and strike quality', onTap: () => context.push('/range')),
              FoRow('Practice stats', tone: FoTone.blue, icon: LucideIcons.chartColumn, subtitle: 'How your clubs are trending', onTap: () => context.push('/practice/analytics')),
            ]),
            const SizedBox(height: 28),
            _header('Rounds', link: rounds.isEmpty ? null : 'See all ${rounds.length}', onLink: () => context.push('/rounds-history')),
            if (rounds.isNotEmpty) ...[_recent(context, rounds.take(3).toList()), const SizedBox(height: 12)],
            FoList([
              FoRow('Scan a paper card', tone: FoTone.pink, icon: LucideIcons.scanLine, subtitle: 'We read the scores for you', onTap: () => context.push('/scanner/camera')),
            ]),
          ]),
        ),
      ],
    );
  }

  // ── start a round ─────────────────────────────────────────────────────

  Widget _startRound(BuildContext context, String? homeClub, int? homeCourseId, db.Round? lastHome) {
    final hasHome = homeClub != null && homeClub.isNotEmpty && homeCourseId != null;
    final short = hasHome ? homeClub.trim().split(RegExp(r'\s+')).first : null;
    final String line;
    if (!hasHome) {
      line = 'Pick a course and tees';
    } else if (lastHome == null) {
      line = 'You haven’t played here yet';
    } else {
      final tee = lastHome.tee.trim();
      line = ['Last played ${DateFormat('EEE d MMM').format(lastHome.playedAt)}', if (tee.isNotEmpty) '${tee[0].toUpperCase()}${tee.substring(1)} tees'].join(' · ');
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Start a round', style: Fo.t(15, weight: FontWeight.w600, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 2),
        Semantics(
          header: true,
          child: Text(hasHome ? homeClub : 'Where are you playing?', style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28, spacing: -0.4)),
        ),
        const SizedBox(height: 2),
        Text(line, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            flex: 13,
            child: FoPill(
              label: hasHome ? (lastHome == null ? 'Play $short' : 'Play $short again') : 'Choose a course',
              icon: LucideIcons.flag,
              background: Ob.lime,
              foreground: Ob.ink,
              onTap: () => hasHome ? context.push('/scorecard/intel/$homeCourseId') : context.push('/select-course'),
            ),
          ),
          if (hasHome) ...[
            const SizedBox(width: 10),
            Expanded(
              flex: 10,
              child: FoPill(label: 'Other course', background: _tint, foreground: Ob.lime, onTap: () => context.push('/select-course')),
            ),
          ],
        ]),
      ]),
    );
  }

  // ── four ways to get a game ───────────────────────────────────────────

  Widget _tiles(BuildContext context, String? homeClub, List<CasualTeeTimeBooking> bookings) {
    final now = DateTime.now();
    DateTime at(CasualTeeTimeBooking b) {
      final p = b.teeTime.split(':');
      return DateTime(b.bookingDate.year, b.bookingDate.month, b.bookingDate.day, int.tryParse(p[0]) ?? 0, p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
    }

    final upcoming = bookings.where((b) => !b.isCancelled && at(b).isAfter(now)).toList()..sort((a, b) => at(a).compareTo(at(b)));
    final next = upcoming.isEmpty ? null : upcoming.first;
    final club = homeClub == null || homeClub.isEmpty ? null : _abbrev(homeClub);

    final tiles = [
      _Tile(FoTone.blue, LucideIcons.calendarPlus, 'Book a tee time', club == null ? 'Any club' : 'Your club', club ?? 'Pick a club', 'Choose a day and time', () => context.push('/book-tee-time')),
      _Tile(
        FoTone.indigo,
        LucideIcons.clock,
        'My tee times',
        'Next',
        next == null ? 'None booked' : DateFormat('EEE HH:mm').format(at(next)),
        next == null ? 'Coming up and past' : _abbrev(next.courseName),
        () => context.push('/tee-times'),
      ),
      _Tile(FoTone.teal, LucideIcons.qrCode, 'Join a round', 'A friend started one?', 'Scan a code', 'Or type it in', () => context.push('/select-course', extra: {'start': 'join'})),
      _Tile(FoTone.orange, LucideIcons.users, 'Group round', 'Score together', 'Live cards', 'Pick a course first', () => context.push('/select-course', extra: {'start': 'group'})),
    ];

    Widget pair(_Tile a, _Tile b) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _tile(a)),
            const SizedBox(width: 12),
            Expanded(child: _tile(b)),
          ]),
        );

    return Column(children: [pair(tiles[0], tiles[1]), const SizedBox(height: 12), pair(tiles[2], tiles[3])]);
  }

  Widget _tile(_Tile c) {
    return FoPress(
      onTap: c.onTap,
      label: '${c.title}. ${c.cap}: ${c.value}. ${c.sub}',
      child: Container(
        constraints: const BoxConstraints(minHeight: 186),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: ExcludeSemantics(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              FoTile(c.tone, c.icon, size: 30, iconSize: 18),
              const Spacer(),
              Icon(LucideIcons.chevronRight, size: 16, color: Fo.chev),
            ]),
            const SizedBox(height: 10),
            Text(c.title, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
            const Spacer(),
            const SizedBox(height: 16),
            Text(c.cap, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            Text(c.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)),
            Text(c.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          ]),
        ),
      ),
    );
  }

  // ── lists ─────────────────────────────────────────────────────────────

  Widget _header(String title, {String? link, VoidCallback? onLink}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(child: Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)))),
        if (link != null)
          Semantics(
            link: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onLink,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: Text(link, style: Fo.t(17, color: Ob.lime))),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _recent(BuildContext context, List<db.Round> list) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(children: [
          for (var i = 0; i < list.length; i++) _roundRow(context, list[i], last: i == list.length - 1),
        ]),
      ),
    );
  }

  Widget _roundRow(BuildContext context, db.Round r, {required bool last}) {
    final vs = r.scoreVsPar;
    final par = vs == 0 ? 'E' : (vs > 0 ? '+$vs' : '$vs');
    final tee = r.tee.trim();
    final date = DateFormat('EEE d MMM').format(r.playedAt);
    final meta = [date, '${r.holesPlayed} holes', if (tee.isNotEmpty) '${tee[0].toUpperCase()}${tee.substring(1)}'].join(' · ');

    return Semantics(
      button: true,
      label: 'Open round: ${r.courseName}, $date, ${r.totalScore}, $par',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push('/round/${r.id}'),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            FoCrest(r.courseName),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 66),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(r.courseName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                      const SizedBox(height: 1),
                      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                    Text('${r.totalScore}', style: Fo.t(22, weight: FontWeight.w700, height: 26 / 22)),
                    Text(par, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 16 / 13)),
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// "Karen Country Club" → "Karen CC", "Muthaiga Golf Club" → "Muthaiga GC".
  static String _abbrev(String name) => name.replaceAll(RegExp(r'\s+Country Club$'), ' CC').replaceAll(RegExp(r'\s+Golf Club$'), ' GC');
}

class _Tile {
  const _Tile(this.tone, this.icon, this.title, this.cap, this.value, this.sub, this.onTap);
  final FoTone tone;
  final IconData icon;
  final String title;
  final String cap;
  final String value;
  final String sub;
  final VoidCallback onTap;
}
