import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/services/highlight_card_service.dart';
import '../../core/utils/handicap_trend.dart';
import '../../core/utils/whs_engine.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_stat_card.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/folio/fo_share_card.dart';
import '../onboarding/ob_style.dart';

/// Stats: the Handicap Index on the photo, then everything else for all time
/// or for one month: four headline cards, trends, every hole, how the index
/// is worked out, and how you score at each club.
///
/// Only rounds that count (not finished early) go in. Scores are compared on
/// 18-hole rounds only, so a nine never pulls an average down.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

// Colours from the mock that the Folio kit doesn't have yet.
const _onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));
const _orangeBar = ObColor(Color(0xFFFF9500), Color(0xFFFF9F0A));
const _blueBar = ObColor(Color(0xFF007AFF), Color(0xFF0A84FF));
const _bogey = ObColor(Color(0xFFAEAEB2), Color(0xFF8E8E93));

/// A round and its holes, with the putts when every hole has them.
class _R {
  _R(this.r, this.holes) : putts = _putts(r, holes);
  final db.Round r;
  final List<db.HoleScore> holes;
  final int? putts;

  bool get full => r.holesPlayed >= 18;
  DateTime get day => DateUtils.dateOnly(r.playedAt);

  static int? _putts(db.Round r, List<db.HoleScore> holes) {
    final withPutts = holes.where((h) => h.score > 0 && h.putts != null).toList();
    if (r.holesPlayed < 18 || withPutts.length < 18) return null;
    return withPutts.fold<int>(0, (a, h) => a + h.putts!);
  }
}

double? _mean(Iterable<num> v) => v.isEmpty ? null : v.fold<double>(0, (a, b) => a + b) / v.length;
DateTime _month(DateTime d) => DateTime(d.year, d.month);
bool _sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;
String _toPar(int v) => v == 0 ? 'Level' : (v > 0 ? '+$v' : '−${-v}');

/// "Muthaiga Golf Club" → "Muthaiga"; "Royal Nairobi Golf Club" → "Royal Nairobi".
String _shortClub(String name) {
  final w = name.trim().split(RegExp(r'\s+'));
  if (w.length > 1 && const {'royal', 'the'}.contains(w.first.toLowerCase())) return '${w[0]} ${w[1]}';
  return w.first;
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  static const _banner = 'assets/images/stats-banner.webp';

  /// The month shown, or null for all time.
  DateTime? _pick;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(roundsProvider).valueOrNull ?? const <db.Round>[];
    final holes = ref.watch(statsHoleScoresProvider).valueOrNull ?? const <int, List<db.HoleScore>>{};
    final handicap = ref.watch(handicapProvider).valueOrNull;

    // Rounds that count, oldest first.
    final counted = [for (final r in all.where((r) => r.useForAnalytics)) _R(r, holes[r.id] ?? const [])]..sort((a, b) => a.r.playedAt.compareTo(b.r.playedAt));
    final months = {for (final x in counted.reversed) _month(x.r.playedAt)}.toList();
    if (_pick != null && !months.contains(_pick)) _pick = null;

    final history = _IndexHistory(counted);

    return FoPhotoPage(
      banner: _banner,
      tail: 60,
      gap: 20,
      stripLead: 140,
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(counted.isNotEmpty),
          const SizedBox(height: 28),
          _index(handicap, history),
          if (months.isNotEmpty) ...[const SizedBox(height: 40), _chips(months)],
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: counted.isEmpty ? [_empty()] : _content(counted, handicap, history)),
        ),
      ],
    );
  }

  // ── on the photo ────────────────────────────────────────────────────────

  Widget _header(bool canShare) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'Stats',
              style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -0.4, shadows: Fo.photoShadow),
            ),
          ),
        ),
        if (canShare)
          FoPress(
            onTap: _share,
            label: 'Share your stats',
            child: FoGlassCircle(child: Icon(LucideIcons.share, size: 20, color: Ob.cream)),
          ),
      ],
    ),
  );

  Widget _index(HandicapStatus? h, _IndexHistory history) {
    final current = h?.currentIndex;
    final white = Fo.onPhotoA(.92);
    final first = history.first;
    // The same baseline as every "since (month)" line: the index going into that month.
    final base = first == null ? null : indexGoingInto(history.points, first.$1);
    final delta = current != null && base != null ? current - base : null;
    final since = first == null ? null : DateFormat(first.$1.year == DateTime.now().year ? 'MMMM' : 'MMMM y').format(first.$1);
    final line = current == null
        ? 'Appears after ${h?.roundsNeededForUpdate ?? 3} more rounds'
        : [if (h?.lowIndex != null) 'Low ${h!.lowIndex!.toStringAsFixed(1)}', 'World Handicap System'].join(' · ');
    final showDelta = delta != null && delta.abs() >= 0.05;
    final label = ['Handicap Index ${current?.toStringAsFixed(1) ?? 'not set yet'}', if (showDelta) '${delta < 0 ? 'down' : 'up'} ${delta.abs().toStringAsFixed(1)} since $since', line].join(', ');

    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Handicap Index',
              style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15, shadows: Fo.photoShadow),
            ),
            Row(
              children: [
                Text(
                  current?.toStringAsFixed(1) ?? '—',
                  style: Fo.t(72, weight: FontWeight.w700, color: current == null ? Fo.onPhotoA(.5) : Fo.onPhoto, height: 78 / 72, spacing: -2, shadows: Fo.photoShadow),
                ),
                if (showDelta) ...[
                  const SizedBox(width: 14),
                  // Lower is better: a falling index is a green triangle down.
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    FoTrend(change: delta, value: delta.abs().toStringAsFixed(1), higherIsBetter: false, fontSize: 17, onPhoto: true),
                    const SizedBox(height: 2),
                    Text('since $since', style: Fo.t(13, color: white, height: 18 / 13, shadows: Fo.photoShadow)),
                  ]),
                ],
              ],
            ),
            Text(
              line,
              style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chips(List<DateTime> months) => FoMonthChips(months: months, pick: _pick, onPick: (m) => setState(() => _pick = m));

  // ── below the photo ─────────────────────────────────────────────────────

  Widget _empty() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'No rounds yet',
          style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
        ),
        const SizedBox(height: 2),
        Text(
          'Play a round and your stats start here.',
          style: Fo.t(15, color: Fo.sec, height: 20 / 15),
        ),
        const SizedBox(height: 14),
        FoPill(label: 'Start a round', icon: LucideIcons.flag, height: 44, fontSize: 15, background: Fo.green, foreground: _onAccent, onTap: () => context.push('/select-course')),
      ],
    ),
  );

  List<Widget> _content(List<_R> counted, HandicapStatus? h, _IndexHistory history) {
    final now = DateTime.now();
    final pick = _pick;
    final shown = pick == null ? counted : counted.where((x) => _sameMonth(x.r.playedAt, pick)).toList();

    final (head, headSub) = _period(counted, shown, pick, now);

    return [
      _h2(head, sub: headSub),
      _Cards(shown: shown, all: counted, month: pick),
      const SizedBox(height: 28),
      _trends(counted, h, history),
      ..._everyHole(shown),
      ..._howIndex(h),
      ..._byCourse(shown),
    ];
  }

  /// The heading for what's shown: "All time" / "20 rounds since 2 August".
  static (String, String) _period(List<_R> counted, List<_R> shown, DateTime? pick, DateTime now) {
    if (pick == null) {
      final start = counted.first.r.playedAt;
      return ('All time', '${_n(counted.length, 'round')} since ${DateFormat(start.year == now.year ? 'd MMMM' : 'd MMMM y').format(start)}');
    }
    return (
      DateFormat(pick.year == now.year ? 'MMMM' : 'MMMM y').format(pick),
      _sameMonth(pick, now) ? '${_n(shown.length, 'round')} so far' : _n(shown.length, 'round'),
    );
  }

  static String _n(int n, String what) => '$n ${n == 1 ? what : '${what}s'}';

  // Trends: the latest stretch against the one before it.
  Widget _trends(List<_R> counted, HandicapStatus? h, _IndexHistory history) {
    final now = DateTime.now();
    final pick = _pick;
    final List<_R> recent, before;
    final String note;
    double recentMonths = 2, beforeMonths = 1;
    DateTime recentStart, recentEnd;
    if (pick == null) {
      recentStart = DateTime(now.year, now.month - 1);
      recentEnd = DateTime(now.year, now.month + 1);
      recent = counted.where((x) => !x.r.playedAt.isBefore(recentStart)).toList();
      before = counted.where((x) => x.r.playedAt.isBefore(recentStart)).toList();
      if (before.isNotEmpty) {
        final first = _month(before.first.r.playedAt);
        beforeMonths = math.max(1, (recentStart.year - first.year) * 12 + recentStart.month - first.month).toDouble();
      }
      note = before.isEmpty ? 'Your last 2 months. Keep playing to see how they compare.' : 'Your last 2 months compared with the months before.';
    } else {
      final prev = DateTime(pick.year, pick.month - 1);
      recentStart = pick;
      recentEnd = DateTime(pick.year, pick.month + 1);
      recent = counted.where((x) => _sameMonth(x.r.playedAt, pick)).toList();
      before = counted.where((x) => _sameMonth(x.r.playedAt, prev)).toList();
      recentMonths = beforeMonths = 1;
      final name = DateFormat('MMMM').format(pick), prevName = DateFormat('MMMM').format(prev);
      note = before.isEmpty ? 'No rounds in $prevName to compare $name with.' : (_sameMonth(pick, now) ? '$name so far, compared with $prevName.' : '$name compared with $prevName.');
    }

    double? avgScore(List<_R> l) => _mean(l.where((x) => x.full).map((x) => x.r.totalScore));
    double? avgPutts(List<_R> l) => _mean(l.map((x) => x.putts).whereType<int>());
    final idxNow = pick == null || _sameMonth(pick, now) ? h?.currentIndex : history.at(recentEnd);
    final idxBefore = history.at(recentStart);

    final items = <FoTrendItem>[
      FoTrendItem('Average score', avgScore(recent), before.isEmpty ? null : avgScore(before), Fo.green),
      FoTrendItem('Putts per round', avgPutts(recent), before.isEmpty ? null : avgPutts(before), Fo.blue),
      pick == null
          ? FoTrendItem('Rounds a month', recent.length / recentMonths, before.isEmpty ? null : before.length / beforeMonths, Fo.orange, higherIsBetter: true)
          : FoTrendItem('Rounds', recent.length.toDouble(), before.isEmpty ? null : before.length.toDouble(), Fo.orange, whole: true, higherIsBetter: true),
      FoTrendItem('Handicap Index', idxNow, idxBefore, Fo.green),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _h2('Trends'),
        FoTrendsCard(items: items, note: note),
      ],
    );
  }

  List<Widget> _everyHole(List<_R> shown) {
    final holes = [for (final x in shown) ...x.holes.where((h) => h.score > 0 && h.par > 0)];
    if (holes.isEmpty) return const [];
    final eagles = holes.any((h) => h.score - h.par <= -2);
    final counts = [
      holes.where((h) => h.score < h.par).length,
      holes.where((h) => h.score == h.par).length,
      holes.where((h) => h.score == h.par + 1).length,
      holes.where((h) => h.score >= h.par + 2).length,
    ];
    final kinds = [(eagles ? 'Birdies+' : 'Birdies', _blueBar as Color), ('Pars', Fo.green as Color), ('Bogeys', _bogey as Color), ('Double+', Ob.warn)];

    String? parAvg(int par) {
      final v = _mean(holes.where((h) => h.par == par).map((h) => h.score));
      return v?.toStringAsFixed(1);
    }

    // Nines from 18-hole rounds with all nine holes scored.
    double? nine(bool front) => _mean([
      for (final x in shown.where((x) => x.full))
        if (x.holes.where((h) => h.score > 0 && (front ? h.holeNumber <= 9 : h.holeNumber > 9)).length == 9)
          x.holes.where((h) => front ? h.holeNumber <= 9 : h.holeNumber > 9).fold<int>(0, (a, h) => a + h.score),
    ]);
    final front = nine(true), back = nine(false);

    Widget stat(String label, String value, {Widget? lead, String? sub, Color? subColor}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 5)],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Fo.t(12, color: Fo.sec, height: 16 / 12),
              ),
            ),
          ],
        ),
        Text(
          value,
          style: Fo.t(20, weight: FontWeight.w700, height: 26 / 20),
        ),
        if (sub != null)
          Text(
            sub,
            style: Fo.t(12, weight: FontWeight.w600, color: subColor, height: 16 / 12),
          ),
      ],
    );

    Widget grid(List<Widget> cells) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cells.length; i++) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: cells[i])],
      ],
    );

    final pars = [
      for (final p in [3, 4, 5])
        if (parAvg(p) case final v?) (p, v),
    ];

    return [
      const SizedBox(height: 28),
      _h2('Every hole'),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: '${holes.length} holes: ${counts[0]} ${kinds[0].$1.toLowerCase()}, ${counts[1]} pars, ${counts[2]} bogeys, ${counts[3]} doubles or worse',
              excludeSemantics: true,
              child: SizedBox(
                height: 14,
                child: Row(
                  children: [
                    for (var i = 0, shown = 0; i < 4; i++)
                      if (counts[i] > 0) ...[
                        if (shown++ > 0) const SizedBox(width: 3),
                        Expanded(
                          flex: counts[i],
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 4),
                            decoration: BoxDecoration(color: kinds[i].$2, borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            ExcludeSemantics(
              child: grid([
                for (var i = 0; i < 4; i++)
                  stat(
                    kinds[i].$1,
                    '${counts[i]}',
                    lead: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: kinds[i].$2, shape: BoxShape.circle),
                    ),
                  ),
              ]),
            ),
            if (pars.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(height: 1, color: Fo.sep),
              const SizedBox(height: 14),
              grid([
                for (final (p, v) in pars)
                  Builder(
                    builder: (_) {
                      final over = double.parse(v) - p;
                      final o = over.abs() < 0.05 ? 'Level' : '${over > 0 ? '+' : '−'}${over.abs().toStringAsFixed(1)}';
                      return Semantics(
                        label: 'Par $p average $v, $o a hole',
                        excludeSemantics: true,
                        child: stat('Par $p average', v, sub: '$o a hole', subColor: over > 0.05 ? Ob.warn : Fo.green),
                      );
                    },
                  ),
              ]),
            ],
            if (front != null && back != null) ...[
              const SizedBox(height: 14),
              Container(height: 1, color: Fo.sep),
              const SizedBox(height: 14),
              grid([stat('Front 9 average', front.toStringAsFixed(1)), stat('Back 9 average', back.toStringAsFixed(1))]),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _howIndex(HandicapStatus? h) {
    final all = ref.watch(roundsProvider).valueOrNull ?? const <db.Round>[];
    // The latest 20 that count, newest first, as the index uses them.
    final pool = all.where((r) => r.useForAnalytics).take(20).where((r) => r.scoreDifferential != null).toList();
    if (h == null || h.currentIndex == null || pool.isEmpty) return const [];
    final green = pool.where((r) => h.bestRoundIds.contains(r.id)).toList();
    if (green.isEmpty) return const [];
    final worst = green.map((r) => r.scoreDifferential!).reduce(math.max);
    final avg = h.bestAverage, adjusted = h.bestAverageWithMultiplier;
    final n = green.length;

    final String how;
    if (avg != null && adjusted != null && (adjusted * 10).round() == (h.currentIndex! * 10).round()) {
      how = (adjusted - avg).abs() < 0.005
          ? 'Your index is the average of the $n green ${n == 1 ? 'one' : 'ones'}: ${avg.toStringAsFixed(2)}, shown as ${h.currentIndex!.toStringAsFixed(1)}.'
          : 'Your index starts from the average of the $n green ${n == 1 ? 'one' : 'ones'}, ${avg.toStringAsFixed(2)}, adjusted because you have fewer than 20 rounds.';
    } else {
      how =
          'Your index starts from the average of the $n green ${n == 1 ? 'one' : 'ones'}${avg == null ? '' : ', ${avg.toStringAsFixed(2)}'}, then the World Handicap System limits how fast it can move.';
    }
    final beat = pool.length == 20 ? ' A round with a differential under ${worst.toStringAsFixed(1)} would count toward it.' : '';

    return [
      const SizedBox(height: 28),
      _h2('How your index is worked out', sub: 'Always your latest ${pool.length == 20 ? 20 : pool.length} rounds, whatever the filter.'),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GridView.count(
              crossAxisCount: 5,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.55,
              children: [
                for (final r in pool)
                  Builder(
                    builder: (_) {
                      final on = h.bestRoundIds.contains(r.id);
                      return Semantics(
                        label: 'Differential ${r.scoreDifferential!.toStringAsFixed(1)}${on ? ', counts' : ''}',
                        excludeSemantics: true,
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: on ? Fo.green : Fo.fill, borderRadius: BorderRadius.circular(10)),
                          child: Text(
                            r.scoreDifferential!.toStringAsFixed(1),
                            style: Fo.t(15, weight: FontWeight.w600, color: on ? _onAccent : Fo.sec),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '$how$beat',
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _byCourse(List<_R> shown) {
    if (shown.isEmpty) return const [];
    final byClub = <String, List<_R>>{};
    for (final x in shown) {
      (byClub[x.r.courseName.trim().toLowerCase()] ??= []).add(x);
    }
    final rows = byClub.values.toList()..sort((a, b) => b.length.compareTo(a.length));
    final month = _pick != null;

    return [
      const SizedBox(height: 28),
      _h2('By course'),
      ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++)
                Builder(
                  builder: (_) {
                    final list = rows[i];
                    final r = list.last.r; // latest
                    final full = list.where((x) => x.full).toList();
                    final scores = (full.isNotEmpty ? full : list).map((x) => x.r.totalScore);
                    final avg = _mean(scores)!;
                    final best = scores.reduce(math.min);
                    final sub = [_n(list.length, 'round'), month ? DateFormat('EEE d MMM').format(r.playedAt) : 'best $best'].join(' · ');
                    final avgLabel = full.isNotEmpty ? 'average' : '9-hole average';
                    final last = i == rows.length - 1;
                    return Semantics(
                      button: true,
                      label: '${r.courseName}, $sub, ${avg.toStringAsFixed(1)} $avgLabel',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => context.push('/scorecard/intel/${r.courseId}'),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Row(
                            children: [
                              FoCrest(r.courseName, size: 36, radius: 10),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Container(
                                  constraints: const BoxConstraints(minHeight: 62),
                                  padding: const EdgeInsets.only(right: 16),
                                  decoration: BoxDecoration(
                                    border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep)),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              r.courseName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Fo.t(17, height: 22 / 17),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              sub,
                                              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            avg.toStringAsFixed(1),
                                            style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            avgLabel,
                                            style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _h2(String text, {String? sub}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            text,
            style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2),
          ),
        ),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(
            sub,
            style: Fo.t(15, color: Fo.sec, height: 20 / 15),
          ),
        ],
      ],
    ),
  );

  // ── share ───────────────────────────────────────────────────────────────

  Future<void> _share() async {
    final all = ref.read(roundsProvider).valueOrNull ?? const <db.Round>[];
    final holes = await ref.read(statsHoleScoresProvider.future);
    if (!mounted) return;
    final h = ref.read(handicapProvider).valueOrNull;
    final profile = ref.read(userProfileProvider).valueOrNull;
    final user = ref.read(authStateProvider).valueOrNull;
    final counted = [for (final r in all.where((r) => r.useForAnalytics)) _R(r, holes[r.id] ?? const [])]..sort((a, b) => a.r.playedAt.compareTo(b.r.playedAt));
    if (counted.isEmpty) return;
    final history = _IndexHistory(counted);
    final pick = _pick;
    final shown = pick == null ? counted : counted.where((x) => _sameMonth(x.r.playedAt, pick)).toList();
    final (head, headSub) = _period(counted, shown, pick, DateTime.now());
    final profileName = profile?.name.trim();
    final name = (profileName != null && profileName.isNotEmpty) ? profileName : (user?.displayName ?? 'Golfer');
    final avatar = profile?.avatarUrl ?? user?.photoUrl;

    final card = FoShareCard(
      banner: _banner,
      name: name,
      avatarUrl: avatar,
      hero: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 16),
        _index(h, history),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('$head · $headSub', style: Fo.t(15, weight: FontWeight.w600, color: Fo.onPhoto, height: 20 / 15, shadows: Fo.photoShadow)),
        ),
      ]),
      body: Padding(padding: const EdgeInsets.only(top: 14), child: _Cards(shown: shown, all: counted, month: pick)),
    );
    await FoShareCard.preload(context, banner: _banner, avatarUrl: avatar);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Share your stats',
        subtitle: pick == null ? 'Your handicap and all-time numbers, ready for WhatsApp or Instagram.' : 'Your handicap and $head, ready for WhatsApp or Instagram.',
        footer: FoPill(
          label: 'Share',
          icon: LucideIcons.share,
          background: Fo.green,
          foreground: _onAccent,
          onTap: () {
            Navigator.pop(ctx);
            ref.read(highlightCardServiceProvider).shareHighlight(cardWidget: card, context: context, text: 'My golf stats on ScoreCaddie');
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
}

/// The Handicap Index after each round, worked out like [handicapProvider].
class _IndexHistory {
  /// Replayed the same way as the handicap itself, Low Index and caps included.
  _IndexHistory(List<_R> counted) {
    points = WHSEngine.indexHistory([
      for (final x in counted)
        if (x.r.scoreDifferential != null) (x.r.playedAt, x.r.scoreDifferential!),
    ]);
    _after.addAll([for (final p in points) (p.at, p.index)]);
  }

  late final List<IndexPoint> points;
  final _after = <(DateTime, double)>[];

  /// The first index you had, and when.
  (DateTime, double)? get first => _after.isEmpty ? null : _after.first;

  /// The index you had just before [when], if you had one yet.
  double? at(DateTime when) {
    double? v;
    for (final e in _after) {
      if (!e.$1.isBefore(when)) break;
      v = e.$2;
    }
    return v;
  }
}

/// The four headline cards: rounds, average score, putts and best round,
/// each with a small chart over the period.
class _Cards extends StatelessWidget {
  const _Cards({required this.shown, required this.all, required this.month});
  final List<_R> shown, all;
  final DateTime? month;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final List<Widget> cards;

    if (month == null) {
      // All time: one point a month over (up to) the last six months.
      final last = _month(now);
      final first = _month(all.first.r.playedAt);
      final span = (last.year - first.year) * 12 + last.month - first.month + 1;
      final slots = math.min(6, span);
      final ms = [for (var i = slots - 1; i >= 0; i--) DateTime(last.year, last.month - i)];
      List<_R> inM(DateTime m) => all.where((x) => _sameMonth(x.r.playedAt, m)).toList();
      double x(int i) => slots == 1 ? .5 : i / (slots - 1);
      final from = DateFormat('MMM').format(ms.first), to = DateFormat('MMM').format(ms.last);

      final full = all.where((x) => x.full).toList();
      final avg = _mean(full.map((x) => x.r.totalScore));
      final firstAvg = () {
        for (final m in ms) {
          final v = _mean(inM(m).where((x) => x.full).map((x) => x.r.totalScore));
          if (v != null) return (m, v);
        }
        return null;
      }();
      final puttRounds = all.where((x) => x.putts != null).toList();
      final best = full.isEmpty ? null : full.reduce((a, b) => b.r.totalScore < a.r.totalScore ? b : a);
      final monthBests = [for (var i = 0; i < slots; i++) _bestOf(inM(ms[i]))];
      final worstBest = monthBests.whereType<int>().fold<int>(0, math.max);

      cards = [
        FoStatCard(
          title: 'Rounds',
          cap: '${(all.length / span).toStringAsFixed(1)} a month',
          value: '${all.length}',
          color: Fo.orange,
          chart: FoSpark(bars: true, slots: slots, points: [for (var i = 0; i < slots; i++) (x(i), inM(ms[i]).length.toDouble())], color: _orangeBar),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Average score',
          cap: avg == null ? '18-hole rounds only' : (firstAvg == null || _sameMonth(firstAvg.$1, last) ? '18-hole rounds' : _versus(avg, firstAvg.$2)),
          value: avg?.toStringAsFixed(1) ?? '—',
          color: Fo.green,
          chart: FoSpark(
            points: [
              for (var i = 0; i < slots; i++)
                if (_mean(inM(ms[i]).where((x) => x.full).map((x) => x.r.totalScore)) case final v?) (x(i), v),
            ],
            color: Fo.green,
          ),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Putts',
          cap: puttRounds.isEmpty ? 'Not recorded yet' : 'Per round',
          value: _mean(puttRounds.map((x) => x.putts!))?.toStringAsFixed(1) ?? '—',
          color: Fo.blue,
          chart: FoSpark(
            points: [
              for (var i = 0; i < slots; i++)
                if (_mean(inM(ms[i]).map((x) => x.putts).whereType<int>()) case final v?) (x(i), v),
            ],
            color: _blueBar,
          ),
          from: from,
          to: to,
        ),
        _bestCard(
          best,
          from,
          to,
          FoSpark(bars: true, slots: slots, points: [for (var i = 0; i < slots; i++) (x(i), monthBests[i] == null ? 0 : (worstBest + 3 - monthBests[i]!).toDouble())], color: Fo.green),
        ),
      ];
    } else {
      // One month: each round on the day it was played.
      final m = month!;
      final days = DateUtils.getDaysInMonth(m.year, m.month);
      double x(_R r) => (r.r.playedAt.day - 1) / (days - 1);
      final prev = DateTime(m.year, m.month - 1);
      final before = all.where((x) => _sameMonth(x.r.playedAt, prev)).toList();
      final from = '1 ${DateFormat('MMM').format(m)}', to = '$days ${DateFormat('MMM').format(m)}';

      final full = shown.where((x) => x.full).toList();
      final avg = _mean(full.map((x) => x.r.totalScore));
      final prevAvg = _mean(before.where((x) => x.full).map((x) => x.r.totalScore));
      final puttRounds = shown.where((x) => x.putts != null).toList();
      final best = full.isEmpty ? null : full.reduce((a, b) => b.r.totalScore < a.r.totalScore ? b : a);
      final worst = full.map((x) => x.r.totalScore).fold<int>(0, math.max);
      final perDay = <int, int>{};
      for (final r in shown) {
        perDay[r.r.playedAt.day] = (perDay[r.r.playedAt.day] ?? 0) + 1;
      }

      cards = [
        FoStatCard(
          title: 'Rounds',
          cap: '${before.length} in ${DateFormat('MMMM').format(prev)}',
          value: '${shown.length}',
          color: Fo.orange,
          chart: FoSpark(bars: true, points: [for (final e in perDay.entries) ((e.key - 1) / (days - 1), e.value.toDouble())], color: _orangeBar),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Average score',
          cap: avg == null ? '18-hole rounds only' : (prevAvg == null ? '18-hole rounds' : _versus(avg, prevAvg)),
          value: avg?.toStringAsFixed(1) ?? '—',
          color: Fo.green,
          chart: FoSpark(daily: true, points: [for (final r in full) (x(r), r.r.totalScore.toDouble())], color: Fo.green),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Putts',
          cap: puttRounds.isEmpty ? 'Not recorded' : 'Per round',
          value: _mean(puttRounds.map((x) => x.putts!))?.toStringAsFixed(1) ?? '—',
          color: Fo.blue,
          chart: FoSpark(daily: true, points: [for (final r in puttRounds) (x(r), r.putts!.toDouble())], color: _blueBar),
          from: from,
          to: to,
        ),
        _bestCard(best, from, to, FoSpark(bars: true, points: [for (final r in full) (x(r), (worst + 3 - r.r.totalScore).toDouble())], color: Fo.green)),
      ];
    }

    return FoStatGrid(cards);
  }

  static int? _bestOf(List<_R> l) {
    final full = l.where((x) => x.full).map((x) => x.r.totalScore);
    return full.isEmpty ? null : full.reduce(math.min);
  }

  static String _versus(double now, double then) {
    if ((now - then).abs() < 0.05) return 'Same as before';
    return '${now < then ? 'Down' : 'Up'} from ${then.toStringAsFixed(1)}';
  }

  Widget _bestCard(_R? best, String from, String to, FoSpark chart) => FoStatCard(
    title: 'Best round',
    cap: best == null ? '18-hole rounds only' : '${_shortClub(best.r.courseName)} · ${DateFormat('d MMM').format(best.r.playedAt)}',
    value: best == null ? '—' : '${best.r.totalScore}',
    unit: best == null ? null : _toPar(best.r.totalScore - best.r.coursePar),
    color: Fo.green,
    chart: chart,
    from: from,
    to: to,
  );
}
