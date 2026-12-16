import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart';
import '../../core/models/analytics_models.dart';
import '../../core/services/highlight_card_service.dart';
import '../../core/utils/unit_formatter.dart';
import '../../screens/onboarding/ob_style.dart';
import 'fo_share_card.dart';
import 'folio.dart';

/// The range photo the Practice stats screen opens with.
const rangeBanner = 'assets/images/range-banner.webp';

/// Strike colours, the same four as the Practice stats mock's "Every ball".
const _good = Fo.good;
const _okay = Fo.okay;
const _miss = Fo.destructive;
const _onAccent = Fo.onAccent;

/// Shows [card] small in a sheet, with one Share button that sends the full
/// 1080 × 1920 image.
Future<void> showPracticeShare(
  BuildContext context, {
  required Widget card,
  required HighlightCardService service,
  required String title,
  required String subtitle,
  required String text,
  String? avatarUrl,
  String banner = rangeBanner,
  String? clubName,
}) async {
  await FoShareCard.preload(context, banner: banner, avatarUrl: avatarUrl, clubName: clubName);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => FoSheet(
      title: title,
      subtitle: subtitle,
      footer: FoPill(
        label: 'Share',
        icon: LucideIcons.share,
        background: Fo.green,
        foreground: _onAccent,
        onTap: () {
          Navigator.pop(ctx);
          service.shareHighlight(cardWidget: card, context: context, text: text);
        },
      ),
      children: [
        Center(
          child: Container(
            width: 207,
            height: 368,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Fo.sep, width: .5),
              boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 24, offset: Offset(0, 8))],
            ),
            child: FittedBox(child: card),
          ),
        ),
      ],
    ),
  );
}

/// One range session as a story image: strike quality on the range photo,
/// then every ball and the clubs used.
class PracticeSessionShareCard extends StatelessWidget {
  const PracticeSessionShareCard({
    super.key,
    required this.session,
    required this.shots,
    required this.clubs,
    required this.formatter,
    required this.name,
    this.drill,
    this.avatarUrl,
  });

  final PracticeSession session;
  final List<PracticeShot> shots;
  final List<Club> clubs;
  final Drill? drill;
  final UnitFormatter formatter;
  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    int n(String q) => shots.where((s) => s.quality == q).length;
    final great = n('GREAT'), good = n('GOOD'), okay = n('OKAY'), miss = n('MISS');
    final graded = great + good + okay + miss;
    final title = switch (session.sessionType) {
      'DRILL' => drill?.name ?? 'Drill',
      'COACH_DRILL' => 'Coach’s drill',
      _ => 'Free practice',
    };
    final mins = session.endTime?.difference(session.startTime).inMinutes;
    final when = [
      DateFormat('EEE d MMM y').format(session.startTime),
      if (mins != null) mins < 1 ? 'under a minute' : '$mins min',
    ].join(' · ');

    final byClub = <int, List<PracticeShot>>{};
    for (final s in shots) {
      byClub.putIfAbsent(s.clubId, () => []).add(s);
    }
    final clubRows = [
      for (final e in byClub.entries)
        _ClubLine(
          clubs.where((c) => c.id == e.key).firstOrNull?.type ?? 'Club',
          e.value.length,
          e.value.where((s) => s.quality == 'GREAT' || s.quality == 'GOOD').length / e.value.length * 100,
          _avg(e.value.map((s) => s.distance)),
        ),
    ]..sort((a, b) => b.balls.compareTo(a.balls));

    return _PracticeLayout(
      name: name,
      avatarUrl: avatarUrl,
      eyebrow: title,
      eyebrowSub: when,
      quality: graded == 0 ? null : (great + good) / graded * 100,
      qualitySub: '${shots.length} ball${shots.length == 1 ? '' : 's'}',
      counts: (great, good, okay, miss),
      clubs: clubRows,
      formatter: formatter,
    );
  }

  static double? _avg(Iterable<double?> xs) {
    final v = xs.whereType<double>().where((d) => d > 0).toList();
    return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
  }
}

/// All practice so far as a story image, from the Practice stats screen.
class PracticeProgressShareCard extends StatelessWidget {
  const PracticeProgressShareCard({super.key, required this.stats, required this.formatter, required this.name, this.avatarUrl});

  final PracticeStats stats;
  final UnitFormatter formatter;
  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final t = stats.totalTime;
    final time = t.inHours > 0 ? '${t.inHours} h ${t.inMinutes.remainder(60)} min' : '${t.inMinutes} min';
    final since = stats.firstSessionAt == null ? '' : ' since ${DateFormat('d MMMM').format(stats.firstSessionAt!)}';
    return _PracticeLayout(
      name: name,
      avatarUrl: avatarUrl,
      eyebrow: 'Practice',
      eyebrowSub: '${stats.totalSessions} session${stats.totalSessions == 1 ? '' : 's'}$since · $time',
      quality: stats.strikeQuality,
      qualitySub: '${stats.graded} ball${stats.graded == 1 ? '' : 's'}',
      counts: (stats.great, stats.good, stats.okay, stats.miss),
      clubs: [
        for (final c in stats.clubBreakdown) _ClubLine(c.clubName, c.ballsHit, c.strikeQuality, c.avgDistance > 0 ? c.avgDistance : null),
      ]..sort((a, b) => b.balls.compareTo(a.balls)),
      formatter: formatter,
    );
  }
}

class _ClubLine {
  const _ClubLine(this.name, this.balls, this.quality, this.carry);
  final String name;
  final int balls;
  final double quality;
  final double? carry;
}

/// Hero on the photo, then "Every ball" and "Club by club", as on Practice stats.
class _PracticeLayout extends StatelessWidget {
  const _PracticeLayout({
    required this.name,
    required this.avatarUrl,
    required this.eyebrow,
    required this.eyebrowSub,
    required this.quality,
    required this.qualitySub,
    required this.counts,
    required this.clubs,
    required this.formatter,
  });

  final String name;
  final String? avatarUrl;
  final String eyebrow, eyebrowSub;
  final double? quality;
  final String qualitySub;
  final (int, int, int, int) counts;
  final List<_ClubLine> clubs;
  final UnitFormatter formatter;

  @override
  Widget build(BuildContext context) {
    final white = Fo.onPhotoA(.92);
    final (great, good, okay, miss) = counts;
    final balls = [('Great', great, Fo.green), ('Good', good, _good), ('Okay', okay, _okay), ('Miss', miss, _miss)];
    final graded = great + good + okay + miss;
    final shown = clubs.take(4).toList();

    return FoShareCard(
      banner: rangeBanner,
      name: name,
      avatarUrl: avatarUrl,
      photoHeight: 420,
      hero: Padding(
        padding: const EdgeInsets.fromLTRB(4, 60, 4, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(eyebrow, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(20, weight: FontWeight.w700, color: Fo.onPhoto, height: 24 / 20, spacing: -0.3, shadows: Fo.photoShadow)),
          Text(eyebrowSub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: white, height: 18 / 13, shadows: Fo.photoShadow)),
          const SizedBox(height: 10),
          Text('Strike quality', style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
          Text(quality == null ? '—' : '${quality!.round()}%', style: Fo.t(64, weight: FontWeight.w700, color: Fo.onPhoto, height: 70 / 64, spacing: -2, shadows: Fo.photoShadow)),
          Text('Of $qualitySub', style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
        ]),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 14),
        if (graded > 0)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                for (final (i, b) in balls.indexed)
                  if (b.$2 > 0)
                    Expanded(
                      flex: b.$2,
                      child: Container(
                        height: 12,
                        margin: EdgeInsets.only(left: i == 0 ? 0 : 3),
                        decoration: BoxDecoration(color: b.$3, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                for (final b in balls)
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(width: 8, height: 8, decoration: BoxDecoration(color: b.$3, shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Text(b.$1, style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
                      ]),
                      Text('${b.$2}', style: Fo.t(20, weight: FontWeight.w700, height: 26 / 20)),
                    ]),
                  ),
              ]),
            ]),
          ),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('Club by club', style: Fo.t(20, weight: FontWeight.w700, height: 26 / 20, spacing: -0.2)),
          ),
          const SizedBox(height: 8),
          for (var r = 0; r < shown.length; r += 2) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _club(shown[r])),
              const SizedBox(width: 8),
              Expanded(child: r + 1 < shown.length ? _club(shown[r + 1]) : const SizedBox()),
            ]),
          ],
        ],
      ]),
    );
  }

  Widget _club(_ClubLine c) {
    final carry = c.carry == null ? null : formatter.formatDistance(c.carry!);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
        Text('${c.quality.round()}%', style: Fo.t(22, weight: FontWeight.w700, height: 26 / 22)),
        Text([
          '${c.balls} ball${c.balls == 1 ? '' : 's'}',
          ?carry,
        ].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 4,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (c.quality.round() > 0) Expanded(flex: c.quality.round().clamp(0, 100), child: ColoredBox(color: Fo.green)),
              if (c.quality.round() < 100) Expanded(flex: 100 - c.quality.round().clamp(0, 100), child: ColoredBox(color: Fo.track)),
            ]),
          ),
        ),
      ]),
    );
  }
}
