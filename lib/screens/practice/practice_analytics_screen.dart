import 'dart:math' as math;

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/services/highlight_card_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_practice_share.dart';
import '../../widgets/folio/fo_stat_card.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

const _onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));
const _orangeBar = ObColor(Color(0xFFFF9500), Color(0xFFFF9F0A));
const _blueBar = ObColor(Color(0xFF007AFF), Color(0xFF0A84FF));
const _orangeTint = ObColor(Color(0x24FF9500), Color(0x33FF9F0A));

const _grades = ['GREAT', 'GOOD', 'OKAY', 'MISS'];
const _shapes = ['Left', 'Straight', 'Right'];

/// One logged ball.
class _Ball {
  const _Ball(this.club, this.quality, this.distance, this.shape);
  final String club;
  final String? quality, shape;
  final double? distance;
  bool get graded => _grades.contains(quality);
  bool get struck => quality == 'GREAT' || quality == 'GOOD';
}

/// One finished session and the balls logged in it.
class _S {
  _S(this.s, this.drill, this.balls);
  final db.PracticeSession s;
  final String? drill;
  final List<_Ball> balls;

  DateTime get at => s.startTime;
  int get minutes => math.max(0, s.endTime!.difference(s.startTime).inMinutes);

  String get title => switch (s.sessionType) {
    'DRILL' => drill ?? 'Drill',
    'COACH_DRILL' => 'Coach’s drill',
    _ => 'Free practice',
  };

  /// Whether the shape buttons (left, straight, right) were used. Older
  /// sessions recorded draw and fade instead, which don't add up with these.
  bool get shapesComparable => balls.every((b) => b.shape == null || _shapes.contains(b.shape));
}

/// Finished sessions, oldest first, with their balls.
final _sessionsProvider = StreamProvider.autoDispose<List<_S>>((ref) {
  final database = ref.watch(databaseProvider);
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  final sessions = database.practiceSessions, shots = database.practiceShots, clubs = database.clubs, drills = database.drills;
  final q = database.select(sessions).join([
    drift.leftOuterJoin(shots, shots.sessionId.equalsExp(sessions.id)),
    drift.leftOuterJoin(clubs, clubs.id.equalsExp(shots.clubId)),
    drift.leftOuterJoin(drills, drills.id.equalsExp(sessions.drillId)),
  ])
    ..where(sessions.userId.equals(uid) & sessions.endTime.isNotNull())
    ..orderBy([drift.OrderingTerm.asc(sessions.startTime)]);
  return q.watch().map((rows) {
    final byId = <int, _S>{};
    for (final r in rows) {
      final s = r.readTable(sessions);
      final x = byId.putIfAbsent(s.id, () => _S(s, r.readTableOrNull(drills)?.name, []));
      final shot = r.readTableOrNull(shots);
      if (shot != null) x.balls.add(_Ball(r.readTableOrNull(clubs)?.type ?? 'Club', shot.quality, shot.distance, shot.shotShape));
    }
    return byId.values.toList();
  });
});

DateTime _month(DateTime d) => DateTime(d.year, d.month);
bool _sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;
String _n(int n, String what) => '$n ${n == 1 ? what : '${what}s'}';

/// Great and good balls out of all graded balls, 0–100; null with none graded.
double? _strike(Iterable<_Ball> balls) {
  var graded = 0, struck = 0;
  for (final b in balls) {
    if (!b.graded) continue;
    graded++;
    if (b.struck) struck++;
  }
  return graded == 0 ? null : struck / graded * 100;
}

Iterable<_Ball> _ballsOf(Iterable<_S> l) => l.expand((x) => x.balls);
double? _mean(Iterable<num> v) => v.isEmpty ? null : v.fold<double>(0, (a, b) => a + b) / v.length;

class PracticeAnalyticsScreen extends ConsumerStatefulWidget {
  const PracticeAnalyticsScreen({super.key});

  @override
  ConsumerState<PracticeAnalyticsScreen> createState() => _PracticeAnalyticsScreenState();
}

class _PracticeAnalyticsScreenState extends ConsumerState<PracticeAnalyticsScreen> {
  static const _banner = 'assets/images/range-banner.webp';

  /// The month shown, or null for all time.
  DateTime? _pick;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(_sessionsProvider).valueOrNull ?? const <_S>[];
    final months = {for (final x in all.reversed) _month(x.at)}.toList();
    if (_pick != null && !months.contains(_pick)) _pick = null;

    final top = MediaQuery.paddingOf(context).top;

    return Stack(fit: StackFit.expand, children: [
      FoPhotoPage(
        banner: _banner,
        tail: 60,
        gap: 20,
        stripLead: 140,
        hero: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            const SizedBox(height: 28),
            _quality(all),
            if (months.isNotEmpty) ...[const SizedBox(height: 24), FoMonthChips(months: months, pick: _pick, onPick: (m) => setState(() => _pick = m))],
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: all.isEmpty ? [_empty()] : _content(all)),
          ),
        ],
      ),
      // Pinned, so back and share stay in reach while the page scrolls.
      Positioned(top: top + 12, left: 20, right: 20, child: _buttons(all.isNotEmpty)),
    ]);
  }

  // ── on the photo ────────────────────────────────────────────────────────

  Widget _buttons(bool canShare) => Row(
    children: [
      FoPress(
        onTap: () => context.canPop() ? context.pop() : context.go('/range'),
        label: 'Back to Range',
        child: FoGlassCircle(child: Icon(LucideIcons.chevronLeft, size: 22, color: Ob.cream)),
      ),
      const Spacer(),
      if (canShare)
        FoPress(
          onTap: _share,
          label: 'Share practice stats',
          child: FoGlassCircle(child: Icon(LucideIcons.share, size: 20, color: Ob.cream)),
        ),
    ],
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Room for [_buttons], pinned over the photo.
        const SizedBox(height: 44 + 8),
        Semantics(
          header: true,
          child: Text(
            'Practice stats',
            style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -0.4, shadows: Fo.photoShadow),
          ),
        ),
      ],
    ),
  );

  /// Strike quality over everything, and how far it has come since the first
  /// month you logged balls.
  Widget _quality(List<_S> all) {
    final white = Fo.onPhotoA(.92);
    final balls = _ballsOf(all);
    final graded = balls.where((b) => b.graded).length;
    final now = _strike(balls);
    final logged = [
      for (final m in {for (final x in all) _month(x.at)})
        if (_strike(_ballsOf(all.where((x) => _sameMonth(x.at, m)))) case final v?) (m, v),
    ];
    final first = logged.length > 1 ? logged.first : null;
    final delta = now == null || first == null ? 0 : now.round() - first.$2.round();
    final showDelta = delta != 0;
    final since = first == null ? '' : DateFormat(first.$1.year == DateTime.now().year ? 'MMMM' : 'MMMM y').format(first.$1);
    final line = graded == 0 ? 'Finish a range session to see it' : 'Of ${_n(graded, 'ball')}';
    final label = ['Strike quality ${now == null ? 'not yet' : '${now.round()}%'}', if (showDelta) '${delta < 0 ? 'down' : 'up'} ${delta.abs()}% since $since', line].join(', ');

    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Strike quality', style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
            Row(
              children: [
                Text(
                  now == null ? '—' : '${now.round()}%',
                  style: Fo.t(72, weight: FontWeight.w700, color: now == null ? Fo.onPhotoA(.5) : Fo.onPhoto, height: 78 / 72, spacing: -2, shadows: Fo.photoShadow),
                ),
                if (showDelta) ...[
                  const SizedBox(width: 14),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    FoTrend(change: delta, value: '${delta.abs()}%', fontSize: 17, onPhoto: true),
                    const SizedBox(height: 2),
                    Text('since $since', style: Fo.t(13, color: white, height: 18 / 13, shadows: Fo.photoShadow)),
                  ]),
                ],
              ],
            ),
            Text(line, style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow)),
          ],
        ),
      ),
    );
  }

  // ── below the photo ─────────────────────────────────────────────────────

  Widget _empty() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('No sessions yet', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
        const SizedBox(height: 2),
        Text('Finish a range session and your practice stats start here.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 14),
        FoPill(
          label: 'Go to Range',
          icon: LucideIcons.target,
          height: 44,
          fontSize: 15,
          background: Fo.green,
          foreground: _onAccent,
          onTap: () => context.canPop() ? context.pop() : context.go('/range'),
        ),
      ],
    ),
  );

  List<Widget> _content(List<_S> all) {
    final now = DateTime.now();
    final pick = _pick;
    final shown = pick == null ? all : all.where((x) => _sameMonth(x.at, pick)).toList();
    final String head, headSub;
    if (pick == null) {
      final start = all.first.at;
      head = 'All time';
      headSub = '${_n(all.length, 'session')} since ${DateFormat(start.year == now.year ? 'd MMMM' : 'd MMMM y').format(start)}';
    } else {
      head = DateFormat(pick.year == now.year ? 'MMMM' : 'MMMM y').format(pick);
      headSub = _sameMonth(pick, now) ? '${_n(shown.length, 'session')} so far' : _n(shown.length, 'session');
    }

    return [
      FoH2(head, sub: headSub),
      _Cards(shown: shown, all: all, month: pick),
      const SizedBox(height: 28),
      _trends(all),
      ..._everyBall(shown),
      ..._clubs(shown),
      ..._recent(shown),
    ];
  }

  // Trends: the latest stretch against the one before it.
  Widget _trends(List<_S> all) {
    final now = DateTime.now();
    final pick = _pick;
    final List<_S> recent, before;
    final String note;
    double recentMonths = 2, beforeMonths = 1;
    if (pick == null) {
      final recentStart = DateTime(now.year, now.month - 1);
      recent = all.where((x) => !x.at.isBefore(recentStart)).toList();
      before = all.where((x) => x.at.isBefore(recentStart)).toList();
      if (before.isNotEmpty) {
        final first = _month(before.first.at);
        beforeMonths = math.max(1, (recentStart.year - first.year) * 12 + recentStart.month - first.month).toDouble();
      }
      note = before.isEmpty ? 'Your last 2 months. Keep practising to see how they compare.' : 'Your last 2 months compared with the months before.';
    } else {
      final prev = DateTime(pick.year, pick.month - 1);
      recent = all.where((x) => _sameMonth(x.at, pick)).toList();
      before = all.where((x) => _sameMonth(x.at, prev)).toList();
      recentMonths = beforeMonths = 1;
      final name = DateFormat('MMMM').format(pick), prevName = DateFormat('MMMM').format(prev);
      note = before.isEmpty ? 'No sessions in $prevName to compare $name with.' : (_sameMonth(pick, now) ? '$name so far, compared with $prevName.' : '$name compared with $prevName.');
    }
    final had = before.isNotEmpty;

    double? perSession(List<_S> l) => _mean(l.map((x) => x.s.totalBalls));

    // The club you hit most lately, and how its strike moved.
    final counts = <String, int>{};
    for (final b in _ballsOf(recent).where((b) => b.graded)) {
      counts[b.club] = (counts[b.club] ?? 0) + 1;
    }
    final top = counts.entries.fold<MapEntry<String, int>?>(null, (a, e) => a == null || e.value > a.value ? e : a)?.key;

    final items = <FoTrendItem>[
      FoTrendItem('Strike quality', _strike(_ballsOf(recent)), had ? _strike(_ballsOf(before)) : null, Fo.green, whole: true, suffix: '%', higherIsBetter: true),
      FoTrendItem('Balls a session', perSession(recent), had ? perSession(before) : null, Fo.blue, whole: true, higherIsBetter: true),
      pick == null
          ? FoTrendItem('Sessions a month', recent.length / recentMonths, had ? before.length / beforeMonths : null, Fo.orange, higherIsBetter: true)
          : FoTrendItem('Sessions', recent.length.toDouble(), had ? before.length.toDouble() : null, Fo.orange, whole: true, higherIsBetter: true),
      top != null
          ? FoTrendItem(
              '$top strike',
              _strike(_ballsOf(recent).where((b) => b.club == top)),
              had ? _strike(_ballsOf(before).where((b) => b.club == top)) : null,
              Fo.green,
              whole: true,
              suffix: '%',
              higherIsBetter: true,
            )
          : FoTrendItem('Minutes a session', _mean(recent.map((x) => x.minutes)), had ? _mean(before.map((x) => x.minutes)) : null, Fo.green, whole: true, higherIsBetter: true),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FoH2('Trends'),
        FoTrendsCard(items: items, note: note),
      ],
    );
  }

  List<Widget> _everyBall(List<_S> shown) {
    final graded = _ballsOf(shown).where((b) => b.graded).toList();
    if (graded.isEmpty) return const [];
    final counts = [for (final g in _grades) graded.where((b) => b.quality == g).length];
    final kinds = [('Great', Fo.green as Color), ('Good', Fo.good as Color), ('Okay', Fo.okay as Color), ('Miss', Fo.destructive as Color)];

    // Shape, from sessions logged with left, straight and right.
    final shaped = _ballsOf(shown.where((x) => x.shapesComparable)).where((b) => _shapes.contains(b.shape)).toList();
    final shapes = [for (final s in _shapes) shaped.where((b) => b.shape == s).length];

    Widget stat(String label, String value, {Color? dot}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (dot != null) ...[
              Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 5),
            ],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, color: Fo.sec, height: 16 / 12))),
          ],
        ),
        Text(value, style: Fo.t(20, weight: FontWeight.w700, height: 26 / 20)),
      ],
    );

    Widget grid(List<Widget> cells) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cells.length; i++) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: cells[i])],
      ],
    );

    String pct(int n) => '${(n / shaped.length * 100).round()}%';

    return [
      const SizedBox(height: 28),
      const FoH2('Every ball'),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: '${_n(graded.length, 'ball')}: ${counts[0]} great, ${counts[1]} good, ${counts[2]} okay, ${counts[3]} ${counts[3] == 1 ? 'miss' : 'misses'}',
              excludeSemantics: true,
              child: SizedBox(
                height: 14,
                child: Row(
                  children: [
                    for (var i = 0, drawn = 0; i < 4; i++)
                      if (counts[i] > 0) ...[
                        if (drawn++ > 0) const SizedBox(width: 3),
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
            ExcludeSemantics(child: grid([for (var i = 0; i < 4; i++) stat(kinds[i].$1, '${counts[i]}', dot: kinds[i].$2)])),
            if (shaped.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(height: 1, color: Fo.sep),
              const SizedBox(height: 14),
              Semantics(
                label: 'Shape: ${pct(shapes[0])} left, ${pct(shapes[1])} straight, ${pct(shapes[2])} right',
                excludeSemantics: true,
                child: grid([for (var i = 0; i < 3; i++) stat(_shapes[i], pct(shapes[i]))]),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _clubs(List<_S> shown) {
    final byClub = <String, List<_Ball>>{};
    for (final b in _ballsOf(shown).where((b) => b.graded)) {
      (byClub[b.club] ??= []).add(b);
    }
    if (byClub.isEmpty) return const [];
    final metres = ref.watch(unitFormatterProvider).units == 'Meters';
    String dist(double yd) => metres ? '${(yd * 0.9144).round()} m' : '${yd.round()} yd';

    final rows = [
      for (final e in byClub.entries)
        (
          name: e.key,
          strike: _strike(e.value)!,
          balls: e.value.length,
          carry: _mean(e.value.where((b) => b.quality != 'MISS' && (b.distance ?? 0) > 0).map((b) => b.distance!)),
        ),
    ];
    // Best strike first; a club with only a few balls goes after the rest.
    rows.sort((a, b) {
      final fewA = a.balls < 5, fewB = b.balls < 5;
      if (fewA != fewB) return fewA ? 1 : -1;
      final c = b.strike.round().compareTo(a.strike.round());
      return c != 0 ? c : b.balls.compareTo(a.balls);
    });

    Widget card(({String name, double strike, int balls, double? carry}) c) {
      final sub = [_n(c.balls, 'ball'), if (c.carry != null) dist(c.carry!)].join(' · ');
      return Semantics(
        label: '${c.name}, ${c.strike.round()}% strike quality, $sub',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
              const SizedBox(height: 6),
              Text('${c.strike.round()}%', style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28)),
              const SizedBox(height: 2),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: Fo.track),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: (c.strike / 100).clamp(0, 1),
                        child: DecoratedBox(decoration: BoxDecoration(color: Fo.green, borderRadius: BorderRadius.circular(2))),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return [
      const SizedBox(height: 28),
      const FoH2('Club by club'),
      for (var i = 0; i < rows.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: card(rows[i])),
              const SizedBox(width: 10),
              Expanded(child: i + 1 < rows.length ? card(rows[i + 1]) : const SizedBox()),
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _recent(List<_S> shown) {
    final list = shown.reversed.take(3).toList();
    if (list.isEmpty) return const [];
    return [
      const SizedBox(height: 28),
      const FoH2('Recent sessions'),
      ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(
            children: [
              for (var i = 0; i < list.length; i++)
                Builder(
                  builder: (_) {
                    final x = list[i];
                    final free = x.s.sessionType != 'DRILL' && x.s.sessionType != 'COACH_DRILL';
                    final strike = _strike(x.balls);
                    final sub = '${DateFormat('EEE d MMM').format(x.at)} · ${_n(x.s.totalBalls, 'ball')}';
                    final last = i == list.length - 1;
                    return Semantics(
                      button: true,
                      label: '${x.title}, $sub${strike == null ? '' : ', ${strike.round()}% strike quality'}',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => context.push('/practice/summary/${x.s.id}'),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(color: free ? Fo.tint : _orangeTint, borderRadius: BorderRadius.circular(10)),
                                child: Icon(free ? LucideIcons.target : LucideIcons.listChecks, size: 20, color: free ? Fo.green : Fo.orange),
                              ),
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
                                            Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                                            const SizedBox(height: 1),
                                            Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (strike != null) Text('${strike.round()}%', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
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

  // ── share ───────────────────────────────────────────────────────────────

  Future<void> _share() async {
    final stats = await ref.read(practiceAnalyticsProvider.future);
    if (!mounted || stats.totalSessions == 0) return;
    final formatter = ref.read(unitFormatterProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(userProfileProvider).valueOrNull;
    final profileName = profile?.name.trim();
    final name = (profileName != null && profileName.isNotEmpty) ? profileName : (user?.displayName ?? 'Golfer');
    final avatar = profile?.avatarUrl ?? user?.photoUrl;
    showPracticeShare(
      context,
      service: ref.read(highlightCardServiceProvider),
      avatarUrl: avatar,
      title: 'Share your practice',
      subtitle: 'Your strike quality and clubs so far, ready for WhatsApp or Instagram.',
      text: 'My practice on ScoreCaddie',
      card: PracticeProgressShareCard(stats: stats, formatter: formatter, name: name, avatarUrl: avatar),
    );
  }
}

/// The four headline cards: sessions, strike quality, balls hit and time,
/// each with a small chart over the period.
class _Cards extends StatelessWidget {
  const _Cards({required this.shown, required this.all, required this.month});
  final List<_S> shown, all;
  final DateTime? month;

  static String _versus(double now, double then) {
    if (now.round() == then.round()) return 'Same as before';
    return '${now < then ? 'Down' : 'Up'} from ${then.round()}%';
  }

  static (String, String?) _time(int minutes) => minutes >= 60 ? ((minutes / 60).toStringAsFixed(1), 'h') : ('$minutes', 'min');

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final sessions = month == null ? all : shown;
    final balls = sessions.fold<int>(0, (a, x) => a + x.s.totalBalls);
    final minutes = sessions.fold<int>(0, (a, x) => a + x.minutes);
    final strike = _strike(_ballsOf(sessions));
    final (time, timeUnit) = _time(minutes);
    final perSession = sessions.isEmpty ? '' : '${(balls / sessions.length).round()} a session';
    final minsPerSession = sessions.isEmpty ? '' : '${(minutes / sessions.length).round()} min a session';
    const graded = 'Great and good balls';

    if (month == null) {
      // All time: one slot a month over (up to) the last six months.
      final last = _month(now);
      final first = _month(all.first.at);
      final span = (last.year - first.year) * 12 + last.month - first.month + 1;
      final slots = math.min(6, span);
      final ms = [for (var i = slots - 1; i >= 0; i--) DateTime(last.year, last.month - i)];
      List<_S> inM(DateTime m) => all.where((x) => _sameMonth(x.at, m)).toList();
      double x(int i) => slots == 1 ? .5 : i / (slots - 1);
      final from = DateFormat('MMM').format(ms.first), to = DateFormat('MMM').format(ms.last);
      final firstStrike = () {
        for (final m in ms) {
          if (_strike(_ballsOf(inM(m))) case final v?) return (m, v);
        }
        return null;
      }();

      return FoStatGrid([
        FoStatCard(
          title: 'Sessions',
          cap: '${(all.length / span).toStringAsFixed(1)} a month',
          value: '${all.length}',
          color: Fo.orange,
          chart: FoSpark(bars: true, slots: slots, points: [for (var i = 0; i < slots; i++) (x(i), inM(ms[i]).length.toDouble())], color: _orangeBar),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Strike quality',
          cap: strike == null || firstStrike == null || _sameMonth(firstStrike.$1, last) ? graded : _versus(strike, firstStrike.$2),
          value: strike == null ? '—' : '${strike.round()}',
          unit: strike == null ? null : '%',
          color: Fo.green,
          chart: FoSpark(
            points: [
              for (var i = 0; i < slots; i++)
                if (_strike(_ballsOf(inM(ms[i]))) case final v?) (x(i), v),
            ],
            color: Fo.green,
          ),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Balls hit',
          cap: perSession,
          value: '$balls',
          color: Fo.blue,
          chart: FoSpark(bars: true, slots: slots, points: [for (var i = 0; i < slots; i++) (x(i), inM(ms[i]).fold<int>(0, (a, s) => a + s.s.totalBalls).toDouble())], color: _blueBar),
          from: from,
          to: to,
        ),
        FoStatCard(
          title: 'Time practising',
          cap: minsPerSession,
          value: time,
          unit: timeUnit,
          color: Fo.green,
          chart: FoSpark(bars: true, slots: slots, points: [for (var i = 0; i < slots; i++) (x(i), inM(ms[i]).fold<int>(0, (a, s) => a + s.minutes).toDouble())], color: Fo.green),
          from: from,
          to: to,
        ),
      ]);
    }

    // One month: each session on the day it happened.
    final m = month!;
    final days = DateUtils.getDaysInMonth(m.year, m.month);
    double x(DateTime d) => (d.day - 1) / (days - 1);
    final prev = DateTime(m.year, m.month - 1);
    final before = all.where((x) => _sameMonth(x.at, prev)).toList();
    final prevStrike = _strike(_ballsOf(before));
    final from = '1 ${DateFormat('MMM').format(m)}', to = '$days ${DateFormat('MMM').format(m)}';
    Map<int, double> perDay(double Function(_S) f) {
      final out = <int, double>{};
      for (final s in shown) {
        out[s.at.day] = (out[s.at.day] ?? 0) + f(s);
      }
      return out;
    }

    List<(double, double)> marks(Map<int, double> d) => [for (final e in d.entries) ((e.key - 1) / (days - 1), e.value)];

    return FoStatGrid([
      FoStatCard(
        title: 'Sessions',
        cap: '${before.length} in ${DateFormat('MMMM').format(prev)}',
        value: '${shown.length}',
        color: Fo.orange,
        chart: FoSpark(bars: true, points: marks(perDay((_) => 1)), color: _orangeBar),
        from: from,
        to: to,
      ),
      FoStatCard(
        title: 'Strike quality',
        cap: strike == null || prevStrike == null ? graded : _versus(strike, prevStrike),
        value: strike == null ? '—' : '${strike.round()}',
        unit: strike == null ? null : '%',
        color: Fo.green,
        chart: FoSpark(
          daily: true,
          points: [
            for (final s in shown)
              if (_strike(s.balls) case final v?) (x(s.at), v),
          ],
          color: Fo.green,
        ),
        from: from,
        to: to,
      ),
      FoStatCard(
        title: 'Balls hit',
        cap: perSession,
        value: '$balls',
        color: Fo.blue,
        chart: FoSpark(bars: true, points: marks(perDay((s) => s.s.totalBalls.toDouble())), color: _blueBar),
        from: from,
        to: to,
      ),
      FoStatCard(
        title: 'Time practising',
        cap: minsPerSession,
        value: time,
        unit: timeUnit,
        color: Fo.green,
        chart: FoSpark(bars: true, points: marks(perDay((s) => s.minutes.toDouble())), color: Fo.green),
        from: from,
        to: to,
      ),
    ]);
  }
}
