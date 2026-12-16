import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' hide Provider;
import '../../core/services/highlight_card_service.dart';
import '../../core/utils/whs_engine.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_share_card.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import '../rounds/rounds_history_screen.dart' show toParText;
import '../../core/utils/tee_rating.dart';

const _banner = 'assets/images/handicap-banner.webp';
const _blueText = ObColor(Color(0xFF0062CC), Color(0xFF409CFF));
const _orangeText = ObColor(Color(0xFFB25000), Color(0xFFFF9F0A));
const _courseInks = [Fo.green, _blueText, _orangeText];

/// Every round the player has, newest first, for the index over the year.
final _allRoundsProvider = StreamProvider<List<Round>>((ref) {
  final db = ref.watch(databaseProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(const []);
  return db.watchAllRounds(user.uid);
});

/// "Karen Country Club" → "Karen"; short enough for a small card.
String _shortCourse(String name) => name
    .replaceAll(RegExp(r'\s+(Golf\s*(&|and)\s*Country\s+Club|Golf\s+Club|Country\s+Club|Golf\s+Course|Sports?\s+Club|Club)$', caseSensitive: false), '')
    .trim();

/// The index at the end of each month this year: (month 1–12, index).
/// Months before the first index are left out.
List<(int, double)> _indexByMonth(List<Round> newestFirst) {
  final now = DateTime.now();
  final history = handicapHistory(newestFirst);
  final out = <(int, double)>[];
  for (var m = 1; m <= now.month; m++) {
    final end = DateTime(now.year, m + 1);
    final last = history.where((p) => p.at.isBefore(end)).lastOrNull;
    if (last != null) out.add((m, last.index));
  }
  return out;
}

class HandicapScreen extends ConsumerWidget {
  const HandicapScreen({super.key});

  Future<void> _share(BuildContext context, WidgetRef ref, HandicapStatus status, double? monthAgo, List<(int, double)> year, List<RoundWithTee> rounds) async {
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(userProfileProvider).valueOrNull;
    final service = ref.read(highlightCardServiceProvider);
    final profileName = profile?.name.trim();
    final name = (profileName != null && profileName.isNotEmpty) ? profileName : (user?.displayName ?? 'Golfer');
    final avatar = profile?.avatarUrl ?? user?.photoUrl;
    final card = _HandicapShareCard(status: status, monthAgo: monthAgo, year: year, rounds: rounds, name: name, avatarUrl: avatar);
    await FoShareCard.preload(context, banner: _banner, avatarUrl: avatar);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Share your handicap',
        subtitle: 'A card with your index and your year, ready for WhatsApp or Instagram.',
        footer: FoPill(
          label: 'Share',
          icon: LucideIcons.share,
          background: Fo.green,
          foreground: Fo.onAccent,
          onTap: () {
            Navigator.pop(ctx);
            service.shareHighlight(cardWidget: card, context: context, text: 'My handicap index is ${status.currentIndex!.toStringAsFixed(1)} on ScoreCaddie');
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(handicapProvider).valueOrNull;
    final rounds = ref.watch(last20RoundsProvider).valueOrNull ?? const <RoundWithTee>[];
    final all = ref.watch(_allRoundsProvider).valueOrNull ?? const <Round>[];
    final index = status?.currentIndex;
    final year = _indexByMonth(all);
    final monthAgo = status?.lastIndex;
    final top = MediaQuery.paddingOf(context).top;

    return Stack(fit: StackFit.expand, children: [
      FoPhotoPage(
        banner: _banner,
        fullScrim: false,
        tail: 150,
        fade: 190,
        gap: 0,
        stripLead: 200,
        hero: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Room for the buttons pinned over the photo below.
          const SizedBox(height: 44 + 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(
              header: true,
              child: Text('Handicap record', style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -0.4, shadows: Fo.photoShadow)),
            ),
          ),
          const SizedBox(height: 28),
          _IndexBlock(status: status, monthAgo: monthAgo),
        ]),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 60),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (year.length >= 2) _YearCard(year),
              if (index != null) ..._strokes(index, rounds),
              ..._best(status, rounds),
              if (status?.bestSum != null && status!.bestRoundIds.isNotEmpty) ...[
                const SizedBox(height: 28),
                const FoH2('The maths'),
                _Maths(status),
              ],
              if (rounds.isNotEmpty) ...[
                const SizedBox(height: 28),
                _Rounds(rounds: rounds, best: status?.bestRoundIds ?? const []),
              ],
            ]),
          ),
        ],
      ),
      // Pinned, so back and share stay in reach while the page scrolls.
      Positioned(
        top: top + 12,
        left: 16,
        right: 16,
        child: Row(children: [
          if (context.canPop()) FoGlassButton(icon: LucideIcons.chevronLeft, label: 'Back to You', onTap: () => context.pop()),
          const Spacer(),
          if (index != null && status != null) FoGlassButton(icon: LucideIcons.share, label: 'Share handicap', onTap: () => _share(context, ref, status, monthAgo, year, rounds)),
        ]),
      ),
    ]);
  }

  /// Course handicaps at the clubs the player has played lately, from the tees they used last.
  List<Widget> _strokes(double index, List<RoundWithTee> rounds) {
    final seen = <int>{};
    final picks = <RoundWithTee>[];
    for (final r in rounds) {
      final t = r.tee;
      if (t == null || t.slopeRating <= 0 || !t.hasPublishedRating || !seen.add(r.round.courseId)) continue;
      picks.add(r);
      if (picks.length == 3) break;
    }
    if (picks.isEmpty) return const [];
    final teeNames = {for (final r in picks) r.tee!.name.trim().toLowerCase()};
    final teeLabel = teeNames.length == 1 && teeNames.first.isNotEmpty ? 'From the ${teeNames.first} tees' : 'From the tees you play';
    return [
      const SizedBox(height: 28),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Semantics(header: true, child: Text('Strokes you get', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
          Text(teeLabel, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ]),
      ),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, r) in picks.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: _StrokesCard(round: r, index: index, ink: _courseInks[i % _courseInks.length])),
          ],
          // Keep cards the same width when there are fewer than three.
          for (var i = picks.length; i < 3; i++) ...[const SizedBox(width: 10), const Expanded(child: SizedBox())],
        ]),
      ),
    ];
  }

  List<Widget> _best(HandicapStatus? status, List<RoundWithTee> rounds) {
    final withDiff = rounds.where((r) => r.round.scoreDifferential != null).toList();
    if (withDiff.isEmpty) {
      return [
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Text(
            status?.roundsNeededForUpdate != null && status!.roundsNeededForUpdate > 0
                ? 'Play ${status.roundsNeededForUpdate} more ${status.roundsNeededForUpdate == 1 ? 'round' : 'rounds'} with a marker and your index works itself out here.'
                : 'Finish a round with a marker and its differential lands here.',
            style: Fo.t(15, color: Fo.sec, height: 20 / 15),
          ),
        ),
      ];
    }
    final best = status?.bestRoundIds ?? const <int>[];
    final bestDiffs = [for (final r in withDiff) if (best.contains(r.round.id)) r.round.scoreDifferential!];
    final toBeat = bestDiffs.isEmpty ? null : bestDiffs.reduce(math.max);
    return [
      const SizedBox(height: 28),
      FoH2('Best ${best.length} of your last ${withDiff.length}'),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Chips(rounds: withDiff, best: best),
          if (toBeat != null) ...[
            const SizedBox(height: 14),
            Text(
              withDiff.length >= 20
                  ? 'Your index comes from the green ones. Beat ${toBeat.toStringAsFixed(1)} and one of them drops out.'
                  : 'Your index comes from the green ones. Each round you add counts until you have 20.',
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ],
        ]),
      ),
    ];
  }
}

class _IndexBlock extends StatelessWidget {
  const _IndexBlock({required this.status, required this.monthAgo});
  final HandicapStatus? status;
  final double? monthAgo;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final index = s?.currentIndex;
    final white = Fo.onPhotoA(.92);
    final trend = monthAgo == null || index == null ? null : double.parse((index - monthAgo!).toStringAsFixed(1));
    final since = DateFormat('MMM').format(DateTime.now().subtract(const Duration(days: 30)));
    final low = s?.lowIndex;
    final atLow = index != null && low != null && index <= low + .001;
    final note = index == null
        ? 'Play ${s?.roundsNeededForUpdate ?? 3} more rounds with a marker to get one'
        : [if (atLow) 'Your lowest yet' else if (low != null) 'Low ${low.toStringAsFixed(1)}', 'World Handicap System'].join(' · ');
    return Semantics(
      label: index == null
          ? 'No handicap index yet. $note'
          : 'Handicap Index ${index.toStringAsFixed(1)}${trend == null || trend == 0 ? '' : ', ${trend < 0 ? 'down' : 'up'} ${trend.abs().toStringAsFixed(1)} since $since'}. $note',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Handicap Index', style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
          Text(
            index?.toStringAsFixed(1) ?? '—',
            style: Fo.t(72, weight: FontWeight.w700, color: Fo.onPhoto, height: 78 / 72, spacing: -2, shadows: Fo.photoShadow).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (trend != null && trend != 0) ...[
            const SizedBox(height: 2),
            _TrendPill(trend: trend, since: since),
          ],
          const SizedBox(height: 8),
          Text(note, style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
          const SizedBox(height: 16),
        ]),
      ),
    );
  }
}

class _TrendPill extends StatelessWidget {
  const _TrendPill({required this.trend, required this.since});
  final double trend;
  final String since;

  @override
  Widget build(BuildContext context) {
    // Lower is better: a fall is good news, in the accent.
    final down = trend < 0;
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: down ? Fo.green : Ob.cardFill, borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(down ? LucideIcons.arrowDown : LucideIcons.arrowUp, size: 15, color: down ? Fo.onAccent : Ob.cream),
        const SizedBox(width: 3),
        Text('${trend.abs().toStringAsFixed(1)} since $since', style: Fo.t(15, weight: FontWeight.w600, color: down ? Fo.onAccent : null, height: 20 / 15)),
      ]),
    );
  }
}

class _YearCard extends StatelessWidget {
  const _YearCard(this.points, {this.chartHeight = 118});
  final List<(int, double)> points;
  final double chartHeight;

  @override
  Widget build(BuildContext context) {
    final change = double.parse((points.last.$2 - points.first.$2).toStringAsFixed(1));
    final from = DateFormat('MMMM').format(DateTime(2000, points.first.$1));
    final sub = change == 0 ? 'Level since $from' : '${change < 0 ? 'Down' : 'Up'} ${change.abs().toStringAsFixed(1)} since $from';
    return Semantics(
      label: 'Your index in ${DateTime.now().year}. $sub',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text('${DateTime.now().year}', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
            Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          ]),
          const SizedBox(height: 12),
          SizedBox(height: chartHeight, child: CustomPaint(painter: _YearPainter(points, line: Fo.green, dot: Ob.cardFill, label: Fo.sec))),
        ]),
      ),
    );
  }
}

class _YearPainter extends CustomPainter {
  _YearPainter(this.points, {required this.line, required this.dot, required this.label});
  final List<(int, double)> points;
  final Color line;
  final Color dot;
  final Color label;

  @override
  void paint(Canvas canvas, Size size) {
    final chartH = size.height - 22;
    const pad = 8.0;
    final lastMonth = DateTime.now().month;
    final months = lastMonth.clamp(2, 12);
    double x(int m) => size.width * (m - 1) / (months - 1);
    final vals = points.map((p) => p.$2);
    var lo = vals.reduce(math.min), hi = vals.reduce(math.max);
    if (hi - lo < 1) {
      final mid = (hi + lo) / 2;
      lo = mid - .5;
      hi = mid + .5;
    }
    // Higher index sits higher on the chart, so a fall reads as going down.
    double y(double v) => pad + (chartH - 2 * pad) * (1 - (v - lo) / (hi - lo));

    final path = Path()..moveTo(x(points.first.$1), y(points.first.$2));
    for (final p in points.skip(1)) {
      path.lineTo(x(p.$1), y(p.$2));
    }
    final area = Path.from(path)
      ..lineTo(x(points.last.$1), chartH)
      ..lineTo(x(points.first.$1), chartH)
      ..close();
    canvas.drawPath(
      area,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [line.withValues(alpha: .28), line.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, 0, size.width, chartH)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final end = Offset(x(points.last.$1), y(points.last.$2));
    canvas.drawCircle(end, 6.25, Paint()..color = dot);
    canvas.drawCircle(end, 5, Paint()..color = line);

    const letters = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
    for (var m = 1; m <= months; m++) {
      final tp = TextPainter(
        text: TextSpan(text: letters[m - 1], style: Fo.t(11, weight: FontWeight.w600, color: label)),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = m == 1 ? 0.0 : m == months ? x(m) - tp.width : x(m) - tp.width / 2;
      tp.paint(canvas, Offset(dx, size.height - tp.height));
    }
  }

  @override
  bool shouldRepaint(_YearPainter old) => old.points != points || old.line != line;
}

class _StrokesCard extends StatelessWidget {
  const _StrokesCard({required this.round, required this.index, required this.ink});
  final RoundWithTee round;
  final double index;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final t = round.tee!;
    final ch = WHSEngine.calculateCourseHandicap(handicapIndex: index, slopeRating: t.slopeRating, courseRating: t.courseRating, par: t.par ?? round.round.coursePar);
    final name = _shortCourse(round.round.courseName);
    return Semantics(
      label: '${round.round.courseName}: $ch strokes from the ${t.name} tees, slope ${t.slopeRating}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FoCrest(round.round.courseName, size: 28, radius: 7),
          const SizedBox(height: 8),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, weight: FontWeight.w600, color: ink, height: 18 / 13)),
          Text('$ch', style: Fo.t(30, weight: FontWeight.w700, height: 36 / 30).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          Text('Slope ${t.slopeRating}', style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
        ]),
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.rounds, required this.best, this.height = 40});
  final List<RoundWithTee> rounds;
  final List<int> best;
  final double height;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        const gap = 8.0;
        final w = (c.maxWidth - gap * 4) / 5;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final r in rounds)
            Builder(builder: (context) {
              final counts = best.contains(r.round.id);
              final v = r.round.scoreDifferential!.toStringAsFixed(1);
              return Semantics(
                label: '$v${counts ? ', counts' : ''}',
                child: Container(
                  width: w,
                  height: height,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: counts ? Fo.green : Fo.fill, borderRadius: BorderRadius.circular(12)),
                  child: Text(v,
                      style: Fo.t(15, weight: counts ? FontWeight.w700 : FontWeight.w500, color: counts ? Fo.onAccent : Fo.sec).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              );
            }),
        ]);
      });
}

class _Maths extends StatelessWidget {
  const _Maths(this.status);
  final HandicapStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final n = s.bestRoundIds.length;
    final adj = s.bestAverageWithMultiplier! - s.bestAverage!;
    // Which rule moved the index off the plain average (WHS Rules 5.8 and 5.9).
    final raw = s.bestAverageWithMultiplier!;
    final hi = s.currentIndex ?? raw;
    final low = s.lowIndex;
    // The index is rounded to one decimal, so compare it with the rounded average.
    final capped = (hi - (raw * 10).roundToDouble() / 10).abs() >= .05;
    final rule = !capped
        ? 'None'
        : low != null && (hi - (low + 5)).abs() < .05
            ? 'Hard cap'
            : low != null && raw - low > 3 && (hi - (low + 3 + (raw - low - 3) / 2)).abs() < .15
                ? 'Soft cap'
                : 'Exceptional score';
    final rows = <(String, String, bool, Color?)>[
      ('Sum of the best $n', s.bestSum!.toStringAsFixed(1), false, null),
      ('Average', s.bestAverage!.toStringAsFixed(2), false, null),
      if (adj.abs() > .01) ('Fewer than 20 rounds', '${adj > 0 ? '+' : '−'}${adj.abs().toStringAsFixed(1)}', false, null),
      ('Cap or exceptional score', rule, false, capped ? null : Fo.sec),
      ('Handicap index', s.currentIndex?.toStringAsFixed(1) ?? '—', true, Fo.green),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(children: [
          for (final (i, (k, v, strong, color)) in rows.indexed)
            Semantics(
              label: '$k, $v',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.only(right: 16),
                  decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep, width: .5))),
                  child: Row(children: [
                    Expanded(child: Text(k, style: Fo.t(17, weight: strong ? FontWeight.w700 : FontWeight.w400, height: 22 / 17))),
                    const SizedBox(width: 12),
                    Text(v,
                        style: Fo.t(strong ? 22 : 17, weight: strong ? FontWeight.w700 : FontWeight.w400, color: color, height: 26 / (strong ? 22 : 17))
                            .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Rounds extends StatefulWidget {
  const _Rounds({required this.rounds, required this.best});
  final List<RoundWithTee> rounds;
  final List<int> best;

  @override
  State<_Rounds> createState() => _RoundsState();
}

class _RoundsState extends State<_Rounds> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final rounds = widget.rounds;
    final shown = _all ? rounds : rounds.take(6).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Semantics(header: true, child: Text('The rounds', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
          if (rounds.length > 6)
            FoPress(
              onTap: () => setState(() => _all = !_all),
              label: _all ? 'Show fewer rounds' : 'See all ${rounds.length} rounds',
              child: Text(_all ? 'Show fewer' : 'See all ${rounds.length}', style: Fo.t(17, color: Fo.green)),
            ),
        ]),
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, r) in shown.indexed) _RoundRow(r, counts: widget.best.contains(r.round.id), last: i == shown.length - 1),
          ]),
        ),
      ),
    ]);
  }
}

class _RoundRow extends StatelessWidget {
  const _RoundRow(this.r, {required this.counts, required this.last});
  final RoundWithTee r;
  final bool counts;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final round = r.round;
    final diff = round.scoreDifferential;
    final sub = '${DateFormat('EEE d MMM').format(round.playedAt)} · ${round.totalScore} (${toParText(round.totalScore - round.coursePar)})';
    final note = diff == null ? 'Not counted' : counts ? 'Counts' : 'Differential';
    return Semantics(
      button: true,
      label: '${round.courseName}, $sub. ${diff == null ? 'No differential' : 'Differential ${diff.toStringAsFixed(1)}'}, $note',
      excludeSemantics: true,
      child: FoPress(
        onTap: () => context.push('/round/${round.id}'),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            FoCrest(round.courseName, size: 40, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep, width: .5))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(round.courseName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(diff?.toStringAsFixed(1) ?? '—',
                        style: Fo.t(17, weight: FontWeight.w600, color: counts ? Fo.green : null, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    Text(note, style: Fo.t(12, color: counts ? Fo.green : Fo.sec, height: 16 / 12)),
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The index as a story image: the number on the photo, then the year and the best eight.
class _HandicapShareCard extends StatelessWidget {
  const _HandicapShareCard({required this.status, required this.monthAgo, required this.year, required this.rounds, required this.name, this.avatarUrl});
  final HandicapStatus status;
  final double? monthAgo;
  final List<(int, double)> year;
  final List<RoundWithTee> rounds;
  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final withDiff = rounds.where((r) => r.round.scoreDifferential != null).toList();
    return FoShareCard(
      banner: _banner,
      name: name,
      avatarUrl: avatarUrl,
      photoHeight: 320,
      hero: Padding(
        padding: const EdgeInsets.fromLTRB(0, 40, 0, 0),
        child: _IndexBlock(status: status, monthAgo: monthAgo),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (year.length >= 2) _YearCard(year, chartHeight: 84),
        if (withDiff.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Best ${status.bestRoundIds.length} of my last ${withDiff.length}', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
              const SizedBox(height: 12),
              _Chips(rounds: withDiff, best: status.bestRoundIds, height: 32),
            ]),
          ),
        ],
      ]),
    );
  }
}
