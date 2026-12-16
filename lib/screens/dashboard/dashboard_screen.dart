import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/providers/club_feed_provider.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/loading_spinner.dart';
import '../../widgets/notifications/notification_bell.dart';
import '../onboarding/ob_style.dart';
import '../provider/coach_dashboard_screen.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(userProfileProvider);
    return profileAsync.when(
      data: (profile) {
        if (profile?.role == 'coach') {
          return CoachDashboardScreen();
        } else {
          return const PlayerDashboardView();
        }
      },
      loading: () => const LoadingSpinner(isFullScreen: true),
      error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
    );
  }
}

/// Player · Today, as on the design canvas: the course photo runs behind the
/// header and the Handicap Index and fades into the page; colour-coded cards
/// for the week, the next tee time and recent rounds follow.
///
/// Draws under the status bar itself (the shell leaves this tab's top inset
/// alone), so the photo reaches the top of the screen.
class PlayerDashboardView extends ConsumerStatefulWidget {
  const PlayerDashboardView({super.key});

  @override
  ConsumerState<PlayerDashboardView> createState() => _PlayerDashboardViewState();
}

class _PlayerDashboardViewState extends ConsumerState<PlayerDashboardView> {
  static const _banner = 'assets/images/home-banner.webp';

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final user = ref.watch(authStateProvider).valueOrNull;

    ref.listen(userProfileProvider, (prev, next) {
      if (next.hasValue && next.value != null) {
        final profile = next.value!;
        final user = ref.read(authStateProvider).valueOrNull;
        if (user != null && user.email != null) {
          ref.read(friendServiceProvider).syncMyProfileToCloud(name: profile.name, email: user.email!, avatarUrl: profile.avatarUrl, handicapIndex: profile.handicap);
        }
      }
    });

    final now = DateTime.now();
    final hour = now.hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    final first = (profile?.name ?? user?.displayName ?? 'Golfer').trim().split(' ').first;
    final userName = first.isEmpty ? 'Golfer' : first[0].toUpperCase() + first.substring(1);

    final handicap = ref.watch(handicapProvider).valueOrNull;
    final trend = ref.watch(handicapTrendProvider).valueOrNull ?? const <double>[];
    final streak = ref.watch(streakProvider).valueOrNull;
    final upcoming = _upcomingTeeTimes(ref.watch(casualTeeTimeBookingsProvider).valueOrNull ?? const []);
    final homeClub = ref.watch(homeClubNameProvider);
    final rounds = ref.watch(roundsProvider);
    return FoPhotoPage(
      banner: _banner,
      onRefresh: () => ref.read(syncServiceProvider).syncAllPending(),
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_header('${DateFormat('EEE d MMM').format(now)} · $greeting, $userName'), const SizedBox(height: 28), _handicap(handicap, trend)],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_thisWeek(streak, rounds.valueOrNull ?? const []), const SizedBox(height: 28), _nextTeeTime(upcoming, homeClub), const SizedBox(height: 28)],
          ),
        ),
        _recentRounds(rounds),
      ],
    );
  }

  // ── header ────────────────────────────────────────────────────────────

  Widget _header(String line) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Today',
                    style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -0.4, shadows: Fo.photoShadow),
                  ),
                ),
              ),
              FoGlassCircle(child: NotificationBell(color: Ob.cream)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            line,
            style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15, shadows: Fo.photoShadow),
          ),
        ],
      ),
    );
  }

  // ── handicap ──────────────────────────────────────────────────────────

  Widget _handicap(HandicapStatus? h, List<double> trend) {
    final current = h?.currentIndex;
    final delta = trend.length >= 2 ? trend.last - trend[trend.length - 2] : null;
    final low = h?.lowIndex;
    final white = Fo.onPhotoA(.92);

    final String line;
    if (current == null) {
      line = 'Appears after ${h?.roundsNeededForUpdate ?? 3} more rounds';
    } else {
      final change = delta == null
          ? null
          : delta.abs() < 0.05
          ? 'No change since your last round'
          : '${delta < 0 ? 'Down' : 'Up'} ${delta.abs().toStringAsFixed(1)} since your last round';
      line = [?change, if (low != null) 'Low ${low.toStringAsFixed(1)}'].join(' · ');
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: 'Handicap Index ${current?.toStringAsFixed(1) ?? 'not set yet'}. $line. Open stats',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => context.go('/analytics'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          'Handicap Index',
                          style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15, shadows: Fo.photoShadow),
                        ),
                      ),
                      Text(
                        'WHS',
                        style: Fo.t(13, color: Fo.onPhotoA(.7), height: 18 / 13, shadows: Fo.photoShadow),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    current == null ? '—' : current.toStringAsFixed(1),
                    style: Fo.t(72, weight: FontWeight.w700, color: current == null ? Fo.onPhotoA(.5) : Fo.onPhoto, height: 78 / 72, spacing: -1.5, shadows: Fo.photoShadow),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    line,
                    style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow),
                  ),
                ],
              ),
            ),
          ),
          if (trend.length >= 2) ...[
            const SizedBox(height: 16),
            Semantics(
              label: 'Handicap over your last ${trend.length} rounds, from ${trend.first.toStringAsFixed(1)} to ${trend.last.toStringAsFixed(1)}',
              child: SizedBox(
                height: 120,
                child: CustomPaint(painter: _TrendPainter(trend), size: Size.infinite),
              ),
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(right: 28),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${trend.length} rounds ago',
                      style: Fo.t(11, color: Fo.onPhotoA(.8), height: 13 / 11),
                    ),
                    Text(
                      'Latest',
                      style: Fo.t(11, color: Fo.onPhotoA(.8), height: 13 / 11),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FoPill(label: 'Start round', icon: LucideIcons.flag, background: Colors.white, foreground: const Color(0xFF245F1D), onTap: () => context.push('/select-course')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FoPill(label: 'Book tee time', background: Colors.white.withValues(alpha: .22), foreground: Colors.white, blur: true, onTap: () => context.push('/book-tee-time')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── this week ─────────────────────────────────────────────────────────

  Widget _thisWeek(StreakInfo? s, List<db.Round> all) {
    final count = s?.count ?? 0;
    final played = s?.playedDatesThisWeek.length ?? 0;
    final sub = switch (s?.status) {
      StreakStatus.active || StreakStatus.atRisk => 'Play by Sunday to make it ${count + 1}',
      StreakStatus.broken => 'One round this week starts a new one',
      StreakStatus.noRounds || null => 'Play once a week to build one',
      StreakStatus.safe => 'You’ve played this week',
    };

    final now = DateTime.now();
    final monday = DateUtils.dateOnly(now).subtract(Duration(days: now.weekday - 1));
    final playedDays = {for (final d in s?.playedDatesThisWeek ?? const <DateTime>[]) DateUtils.dateOnly(d)};

    final streakCard = FoGradCard(
      tone: FoTone.orange,
      label: 'Weekly streak, $count ${count == 1 ? 'week' : 'weeks'}. $sub',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Weekly streak',
                      style: Fo.t(15, weight: FontWeight.w600, color: Fo.onPhotoA(.88), height: 20 / 15),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$count',
                          style: Fo.t(48, weight: FontWeight.w700, color: Colors.white, height: 54 / 48, spacing: -1),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          count == 1 ? 'week' : 'weeks',
                          style: Fo.t(20, weight: FontWeight.w600, color: Colors.white),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(13)),
                child: Text(
                  played == 0 ? '0 of 1 played' : 'Played this week',
                  style: Fo.t(13, weight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: Row(
              children: [for (var i = 0; i < 7; i++) Expanded(child: _day('MTWTFSS'[i], monday.add(Duration(days: i)), DateUtils.dateOnly(now), playedDays))],
            ),
          ),
        ],
      ),
    );

    final forStats = all.where((r) => r.useForAnalytics && r.holesPlayed >= 18).toList();
    final last = forStats.take(20).toList();
    final avg = last.isEmpty ? null : last.fold<int>(0, (a, r) => a + r.totalScore) / last.length;
    db.Round? best;
    for (final r in forStats) {
      if (best == null || r.totalScore < best.totalScore) best = r;
    }
    final firstRound = all.isEmpty ? null : all.last;
    final since = firstRound == null
        ? 'None yet'
        : firstRound.playedAt.year == now.year
        ? 'Since ${DateFormat('MMMM').format(firstRound.playedAt)}'
        : 'Since ${DateFormat('MMM y').format(firstRound.playedAt)}';

    return FoSection(
      title: 'This week',
      tone: FoTone.orange,
      icon: LucideIcons.flame,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          streakCard,
          const SizedBox(height: 10),
          FoStats([
            FoStat('Average', avg == null ? '—' : avg.toStringAsFixed(1), last.isEmpty ? '18-hole rounds' : 'Last ${last.length} rounds', Fo.green),
            FoStat('Best', best == null ? '—' : '${best.totalScore}', best == null ? '18 holes' : '${_shortCourse(best.courseName)}, ${DateFormat('MMM').format(best.playedAt)}', Fo.blue),
            FoStat('Rounds', '${all.length}', since, Fo.violet),
          ]),
        ],
      ),
    );
  }

  Widget _day(String letter, DateTime day, DateTime today, Set<DateTime> played) {
    final isToday = day == today;
    final did = played.contains(day);
    return Column(
      children: [
        Text(
          letter,
          style: Fo.t(13, weight: isToday ? FontWeight.w700 : FontWeight.w600, color: isToday ? Colors.white : Fo.onPhotoA(.78), height: 16 / 13),
        ),
        const SizedBox(height: 6),
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: did ? Colors.white : null,
            border: did ? null : Border.all(color: isToday ? Colors.white : Fo.onPhotoA(.4), width: isToday ? 2.5 : 2),
          ),
          child: did ? const Icon(LucideIcons.check, size: 16, color: Color(0xFFE46F00)) : null,
        ),
      ],
    );
  }

  // ── next tee time ─────────────────────────────────────────────────────

  List<CasualTeeTimeBooking> _upcomingTeeTimes(List<CasualTeeTimeBooking> all) {
    final now = DateTime.now();
    final list = all.where((b) => !b.isCancelled && _teeDateTime(b).isAfter(now)).toList()..sort((a, b) => _teeDateTime(a).compareTo(_teeDateTime(b)));
    return list;
  }

  DateTime _teeDateTime(CasualTeeTimeBooking b) {
    final parts = b.teeTime.split(':');
    return DateTime(b.bookingDate.year, b.bookingDate.month, b.bookingDate.day, int.tryParse(parts[0]) ?? 0, parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
  }

  Widget _nextTeeTime(List<CasualTeeTimeBooking> upcoming, String? homeClub) {
    final String title;
    final String sub;
    final Widget actions;
    const blue = Color(0xFF1F6FD1);
    if (upcoming.isEmpty) {
      title = 'Nothing booked';
      sub = homeClub == null || homeClub.isEmpty ? 'Book a slot at your club' : 'Book a slot at $homeClub';
      actions = Row(
        children: [
          Expanded(
            child: FoPill(label: 'Book a tee time', height: 40, fontSize: 15, background: Colors.white, foreground: blue, onTap: () => context.push('/book-tee-time')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FoPill(label: 'My tee times', height: 40, fontSize: 15, background: Colors.white.withValues(alpha: .2), foreground: Colors.white, onTap: () => context.push('/tee-times')),
          ),
        ],
      );
    } else {
      final b = upcoming.first;
      final t = _teeDateTime(b);
      final days = DateUtils.dateOnly(t).difference(DateUtils.dateOnly(DateTime.now())).inDays;
      final day = days == 0
          ? 'Today'
          : days == 1
          ? 'Tomorrow'
          : DateFormat('EEE d MMM').format(t);
      title = '$day · ${DateFormat('HH:mm').format(t)}';
      sub = b.courseName;
      actions = Row(
        children: [
          Expanded(
            child: FoPill(label: 'See booking', height: 40, fontSize: 15, background: Colors.white, foreground: blue, onTap: () => context.push('/tee-times')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FoPill(label: 'Book another', height: 40, fontSize: 15, background: Colors.white.withValues(alpha: .2), foreground: Colors.white, onTap: () => context.push('/book-tee-time')),
          ),
        ],
      );
    }

    return FoSection(
      title: 'Next tee time',
      tone: FoTone.blue,
      icon: LucideIcons.calendar,
      child: FoGradCard(
        tone: FoTone.blue,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              label: '$title. $sub',
              excludeSemantics: true,
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(14)),
                    child: const Icon(LucideIcons.calendar, size: 24, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 28 / 22),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            actions,
          ],
        ),
      ),
    );
  }

  // ── recent rounds ─────────────────────────────────────────────────────

  static const _roundTones = [FoTone.green, FoTone.teal, FoTone.indigo, FoTone.pink, FoTone.orange];

  Widget _recentRounds(AsyncValue<List<db.Round>> rounds) {
    final list = rounds.valueOrNull ?? const <db.Round>[];
    final Widget body;
    if (list.isEmpty) {
      final msg = rounds.isLoading
          ? 'Loading your rounds…'
          : rounds.hasError
          ? 'Couldn’t load your rounds. Pull down to try again.'
          : 'No rounds yet. Your rounds show up here once you play one.';
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Text(
            msg,
            style: Fo.t(15, color: Fo.sec, height: 20 / 15),
          ),
        ),
      );
    } else {
      final shown = list.take(5).toList();
      body = SizedBox(
        height: 160,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: shown.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) => _roundCard(shown[i], _roundTones[i % _roundTones.length]),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FoSection(
            title: 'Recent rounds',
            tone: FoTone.green,
            icon: LucideIcons.flag,
            link: list.isEmpty ? null : 'See all',
            onLink: () => context.push('/rounds-history'),
            child: const SizedBox.shrink(),
          ),
        ),
        body,
      ],
    );
  }

  Widget _roundCard(db.Round r, FoTone tone) {
    final vsPar = r.scoreVsPar;
    final par = vsPar == 0 ? 'E' : (vsPar > 0 ? '+$vsPar' : '$vsPar');
    final days = DateUtils.dateOnly(DateTime.now()).difference(DateUtils.dateOnly(r.playedAt)).inDays;
    final when = days == 0
        ? 'Today'
        : days < 7
        ? DateFormat('EEE').format(r.playedAt)
        : DateFormat('d MMM').format(r.playedAt);
    final tee = r.tee.trim();
    final meta = [when, if (tee.isNotEmpty) '${tee[0].toUpperCase()}${tee.substring(1)} tees', if (r.holesPlayed < 18) '${r.holesPlayed} holes'].join(' · ');

    return SizedBox(
      width: 148,
      child: FoGradCard(
        tone: tone,
        radius: 18,
        padding: const EdgeInsets.all(16),
        label: '${r.courseName}, $meta. ${r.totalScore}, $par',
        onTap: () => context.push('/round/${r.id}'),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 40,
                child: Text(
                  r.courseName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Fo.t(15, weight: FontWeight.w600, color: Colors.white, height: 20 / 15),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Fo.t(13, color: Fo.onPhotoA(.88), height: 18 / 13),
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${r.totalScore}',
                    style: Fo.t(34, weight: FontWeight.w700, color: Colors.white, height: 41 / 34),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    par,
                    style: Fo.t(15, weight: FontWeight.w600, color: Fo.onPhotoA(.88)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Muthaiga Golf Club" → "Muthaiga", for the small Best note.
  String _shortCourse(String name) {
    final words = name.trim().split(RegExp(r'\s+'));
    return words.isEmpty || words.first.isEmpty ? name : words.first;
  }
}

/// The handicap line on the photo: white line and dots, the latest point
/// ringed, faint whole-number gridlines labelled on the right.
class _TrendPainter extends CustomPainter {
  _TrendPainter(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 32; // room for the axis labels
    var lo = values.reduce(math.min);
    var hi = values.reduce(math.max);
    if (hi - lo < 2) {
      final mid = (hi + lo) / 2;
      lo = mid - 1;
      hi = mid + 1;
    }
    lo -= 0.5;
    hi += 0.5;
    double y(double v) => 8 + (hi - v) / (hi - lo) * (size.height - 16);

    // Whole-number gridlines, at most four.
    final span = (hi - lo).floor();
    final step = math.max(1, (span / 3).ceil());
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: .28)
      ..strokeWidth = 1;
    for (var g = (hi.floor() ~/ step) * step; g >= lo.ceil(); g -= step) {
      final gy = y(g.toDouble());
      canvas.drawLine(Offset(0, gy), Offset(w + 8, gy), grid);
      final tp = TextPainter(
        text: TextSpan(
          text: '$g',
          style: Fo.t(11, color: Colors.white.withValues(alpha: .8)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(size.width - tp.width, gy - tp.height / 2));
    }

    final pts = [for (var i = 0; i < values.length; i++) Offset(i * w / (values.length - 1), y(values[i]))];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final dot = Paint()..color = Colors.white;
    for (final p in pts.take(pts.length - 1)) {
      canvas.drawCircle(p, 2.5, dot);
    }
    canvas.drawCircle(pts.last, 9, Paint()..color = Colors.white.withValues(alpha: .3));
    canvas.drawCircle(pts.last, 5, dot);
  }

  @override
  bool shouldRepaint(_TrendPainter old) => !listEquals(old.values, values);
}
