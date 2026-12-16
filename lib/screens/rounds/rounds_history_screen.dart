import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// Colour for a score relative to par.
Color toParColor(int toPar) => toPar < 0 ? Ob.lime : (toPar <= 5 ? Ob.cream : (toPar <= 15 ? const Color(0xFF2563EB) : Ob.warn));
String toParText(int toPar) => toPar == 0 ? 'E' : (toPar > 0 ? '+$toPar' : '$toPar');

/// Every round, newest first and grouped by month, under a summary of the
/// rounds that count: how many, the best, the average and the last 20.
class RoundsHistoryScreen extends ConsumerWidget {
  const RoundsHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(roundsProvider);
    final rounds = [...(async.valueOrNull ?? const <Round>[])]..sort((a, b) => b.playedAt.compareTo(a.playedAt));

    // Same rounds as Today's Average: full 18s that count for stats.
    final counted = rounds.where((r) => r.useForAnalytics && r.holesPlayed >= 18).toList();
    final last20 = counted.take(20).toList();
    final avg = last20.isEmpty ? null : last20.fold<int>(0, (a, r) => a + r.totalScore) / last20.length;
    final best = counted.isEmpty ? null : counted.map((r) => r.totalScore).reduce((a, b) => a < b ? a : b);

    final byMonth = <String, List<Round>>{};
    for (final r in rounds) {
      byMonth.putIfAbsent(DateFormat('MMMM y').format(r.playedAt), () => []).add(r);
    }

    return FoPage(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Semantics(header: true, child: Text('Your rounds', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
        ),
        const SizedBox(height: 28),
        if (async.isLoading && rounds.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (rounds.isEmpty)
          _empty(context)
        else ...[
          _Summary(total: rounds.length, best: best, avg: avg, last20: last20),
          for (final e in byMonth.entries) ...[
            const SizedBox(height: 28),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Semantics(header: true, child: Text(e.key, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: ColoredBox(
                color: Ob.cardFill,
                child: Column(children: [
                  for (var i = 0; i < e.value.length; i++) _RoundRow(round: e.value[i], avg: avg, last: i == e.value.length - 1),
                ]),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _empty(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('No rounds yet', style: Fo.t(20, weight: FontWeight.w600, height: 25 / 20)),
          const SizedBox(height: 4),
          Text('Score a round and it lands here, with your best and average.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          const SizedBox(height: 16),
          FoPill(label: 'Start a round', icon: LucideIcons.flag, background: Ob.lime, foreground: Ob.ink, onTap: () => context.push('/select-course')),
        ]),
      );
}

/// Rounds, best and average, the last 20 as bars, and one line on the latest.
class _Summary extends StatelessWidget {
  const _Summary({required this.total, required this.best, required this.avg, required this.last20});
  final int total;
  final int? best;
  final double? avg;

  /// Newest first.
  final List<Round> last20;

  @override
  Widget build(BuildContext context) {
    final avgText = avg?.toStringAsFixed(1);
    final oldestFirst = last20.reversed.toList();
    final showChart = oldestFirst.length >= 2 && avg != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            Expanded(child: _figure('$total', 'Rounds')),
            const SizedBox(width: 8),
            Expanded(child: _figure(best?.toString() ?? '–', 'Best', color: best == null ? null : Fo.green)),
            const SizedBox(width: 8),
            Expanded(child: _figure(avgText ?? '–', 'Average')),
          ]),
        ),
        if (showChart) ...[
          const SizedBox(height: 14),
          _chart(oldestFirst),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(children: [
              Text(DateFormat('MMM').format(oldestFirst.first.playedAt), style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
              Expanded(child: Text('Dashed line: your $avgText average', textAlign: TextAlign.center, style: Fo.t(12, color: Fo.sec, height: 16 / 12))),
              Text(DateFormat('MMM').format(oldestFirst.last.playedAt), style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
            ]),
          ),
        ],
        if (last20.isNotEmpty && avg != null) ...[
          const SizedBox(height: 14),
          Container(height: 1, color: Fo.sep),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(_latestLine(), style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
          ),
        ],
      ]),
    );
  }

  /// One plain sentence about the newest counted round against the rest.
  String _latestLine() {
    final latest = last20.first.totalScore;
    if (last20.length == 1) return 'Your first counted round: $latest.';
    if (latest == best) return 'Your latest round was your best.';
    final d = latest - avg!;
    if (d.abs() < 0.05) return 'Your latest round, $latest, matched your average.';
    final by = d.abs().toStringAsFixed(1);
    return d < 0 ? 'Your latest round, $latest, was $by under your average.' : 'Your latest round, $latest, was $by over your average.';
  }

  Widget _figure(String value, String label, {Color? color}) => Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: Fo.t(28, weight: FontWeight.w700, color: color, height: 34 / 28)),
          const SizedBox(height: 1),
          Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]),
      );

  Widget _chart(List<Round> oldestFirst) {
    final scores = [for (final r in oldestFirst) r.totalScore];
    // The best of these bars; on a tie, the latest one.
    var bi = 0;
    for (var i = 0; i < scores.length; i++) {
      if (scores[i] <= scores[bi]) bi = i;
    }
    final latestBest = bi == scores.length - 1;
    return Semantics(
      label: 'Scores of your last ${scores.length} counted rounds, oldest to newest. Best ${scores[bi]}${latestBest ? ', your latest' : ''}. Average ${avg!.toStringAsFixed(1)}.',
      excludeSemantics: true,
      child: SizedBox(
        height: 112,
        width: double.infinity,
        child: CustomPaint(
          painter: _BarsPainter(
            scores: scores,
            bestIndex: bi,
            avg: avg!,
            bar: Fo.track,
            accent: Fo.green,
            line: Fo.sec.withValues(alpha: .7),
          ),
        ),
      ),
    );
  }
}

/// Bars for scores (higher is taller), the best in the accent with its score
/// above it, and a dashed line at the average.
class _BarsPainter extends CustomPainter {
  _BarsPainter({required this.scores, required this.bestIndex, required this.avg, required this.bar, required this.accent, required this.line});
  final List<int> scores;
  final int bestIndex;
  final double avg;
  final Color bar;
  final Color accent;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 5.0;
    final n = scores.length;
    final bw = (size.width - gap * (n - 1)) / n;
    final lo = scores.reduce((a, b) => a < b ? a : b) - 2;
    final hi = scores.reduce((a, b) => a > b ? a : b);
    double h(num v) => 14 + (v - lo) / (hi - lo).clamp(1, 999) * (size.height - 34);

    for (var i = 0; i < n; i++) {
      final x = i * (bw + gap);
      final top = size.height - h(scores[i]);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, top, bw, size.height - top),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(rect, Paint()..color = i == bestIndex ? accent : bar);
    }

    final y = size.height - h(avg);
    final dash = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, y), Offset((x + 3).clamp(0, size.width), y), dash);
    }

    final tp = TextPainter(
      text: TextSpan(text: '${scores[bestIndex]}', style: Fo.t(12, weight: FontWeight.w700, color: accent)),
      textDirection: TextDirection.ltr,
    )..layout();
    final cx = bestIndex * (bw + gap) + bw / 2;
    final left = (cx - tp.width / 2).clamp(0.0, size.width - tp.width);
    tp.paint(canvas, Offset(left, size.height - h(scores[bestIndex]) - 6 - tp.height));
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.scores != scores || old.bestIndex != bestIndex || old.avg != avg || old.bar != bar || old.accent != accent || old.line != line;
}

class _RoundRow extends StatelessWidget {
  const _RoundRow({required this.round, required this.avg, required this.last});
  final Round round;
  final double? avg;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final r = round;
    final toPar = r.totalScore - r.coursePar;
    final date = DateFormat('EEE d MMM').format(r.playedAt);
    final early = !r.useForAnalytics;
    final meta = [date, '${r.holesPlayed} holes', if (early) 'Finished early'].join(' · ');
    // Orange when well over your usual score (2+ over your average); green under par.
    final counts = r.useForAnalytics && r.holesPlayed >= 18;
    final parColor = toPar < 0 ? Fo.green : (counts && avg != null && r.totalScore > avg! + 2 ? Ob.warn : Fo.sec);

    return Semantics(
      button: true,
      label: 'Open round: ${r.courseName}, $meta, ${r.totalScore}, ${toParText(toPar)}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push('/round/${r.id}'),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            FoCrest(r.courseName),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 68),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(r.courseName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                      const SizedBox(height: 1),
                      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                    Text('${r.totalScore}', style: Fo.t(22, weight: FontWeight.w700, height: 26 / 22)),
                    Text(toParText(toPar), style: Fo.t(13, weight: FontWeight.w600, color: parColor, height: 16 / 13)),
                  ]),
                  const SizedBox(width: 8),
                  Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
