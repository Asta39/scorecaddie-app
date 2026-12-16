import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/providers/club_feed_provider.dart';
import '../../core/services/leaderboard_service.dart';
import '../../providers/auth_providers.dart';
import '../../providers/social_providers.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import 'components/club_chip.dart';
import 'components/feed_tab.dart' show ClubNote;
import 'components/overview_tab.dart' show showClubSwitcher;
import '../../core/demo/demo_club.dart';

enum _Scope { friends, club, kenya }

const _gold = Color(0xFFE0A800);
const _silver = Color(0xFFA1A1A6);
const _bronze = Color(0xFFC0763A);
const _youTop = Color(0xFF8583F2);
const _youBottom = Color(0xFF4D4AC8);
const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// Avatar colours, picked per golfer so each keeps theirs.
const _avatars = [
  Color(0xFFE5304F), Color(0xFF1A97AD), Color(0xFFEE7A00), Color(0xFF4D4AC8), Color(0xFFAF52DE),
  Color(0xFFFF2D55), Color(0xFF30B0C7), Color(0xFFFF9500), Color(0xFF5856D6),
];

Color _avatarColor(String id) => _avatars[id.codeUnits.fold<int>(0, (a, c) => a + c) % _avatars.length];

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

String _ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return '$n${switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' }}';
}

/// Who's scoring best: friends, your club's course, or everyone in Kenya,
/// over the last week, month or all time. A podium for the top three, where
/// you stand, then everyone else.
class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  _Scope? _scope;
  TimePeriod _period = TimePeriod.thisMonth;
  ScoringType _scoring = ScoringType.net;

  @override
  Widget build(BuildContext context) {
    final club = ref.watch(activeClubProvider);
    final memberships = ref.watch(userClubMembershipsProvider);
    final courseAsync = club == null ? null : ref.watch(clubCourseProvider(club.clubId));
    final course = courseAsync?.valueOrNull;
    final scope = _scope ?? (club != null || memberships.isLoading ? _Scope.club : _Scope.kenya);
    final me = ref.watch(authStateProvider).valueOrNull?.id;
    final net = _scoring == ScoringType.net;

    final short = club == null ? '' : club.clubName.split(' ').first;
    final where = switch (scope) {
      _Scope.friends => 'with friends',
      _Scope.club => 'at ${short.isEmpty ? 'your club' : short}',
      _Scope.kenya => 'in Kenya',
    };
    final when = switch (_period) { TimePeriod.thisWeek => 'Last 7 days', TimePeriod.thisMonth => 'Last 30 days', TimePeriod.allTime => 'All time' };

    // The club board needs the club's course; without one there's nothing to rank.
    final clubBlocked = scope == _Scope.club && (club == null || (courseAsync != null && !courseAsync.isLoading && course == null));
    final waiting = scope == _Scope.club && club != null && course == null && (courseAsync?.isLoading ?? true);
    final params = LeaderboardParams(
      tab: switch (scope) { _Scope.friends => LeaderboardTab.friends, _Scope.club => LeaderboardTab.course, _Scope.kenya => LeaderboardTab.global },
      period: _period,
      scoring: _scoring,
      courseId: scope == _Scope.club ? course?.id : null,
    );
    final async = clubBlocked || waiting ? null : ref.watch(leaderboardStreamProvider(params));
    final entries = async?.valueOrNull ?? const <LeaderboardEntry>[];
    final loading = waiting || ((async?.isLoading ?? false) && entries.isEmpty);
    final mine = entries.where((e) => e.userId == me).firstOrNull;

    return FoPage(
      onRefresh: () async => ref.invalidate(leaderboardStreamProvider(params)),
      actions: [
        if (club != null) ClubChip(club.clubName, onTap: () => showClubSwitcher(context, ref)),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Semantics(header: true, child: Text('Leaderboard', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
        ),
        const SizedBox(height: 24),
        _ScopeControl(selected: scope, onChanged: (s) => setState(() => _scope = s)),
        const SizedBox(height: 12),
        Row(children: [
          for (final (p, label) in const [(TimePeriod.thisWeek, 'Week'), (TimePeriod.thisMonth, 'Month'), (TimePeriod.allTime, 'All time')]) ...[
            _Chip(label, on: _period == p, onTap: () => setState(() => _period = p)),
            const SizedBox(width: 8),
          ],
          const Spacer(),
          _ScoringChip(net: net, onChanged: (n) => setState(() => _scoring = n ? ScoringType.net : ScoringType.gross)),
        ]),
        const SizedBox(height: 24),
        if (clubBlocked)
          ClubNote(
            icon: LucideIcons.flag,
            title: club == null ? 'No club yet' : 'No course linked',
            body: club == null ? 'Join your club to see how you rank there. Friends and Kenya work without one.' : '${club.clubName} hasn’t linked its course yet, so there’s no club board.',
          )
        else if (loading)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if ((async?.hasError ?? false) && entries.isEmpty)
          const ClubNote(icon: LucideIcons.wifiOff, title: 'Can’t load the rankings', body: 'Check your connection and pull down to try again.')
        else if (entries.isEmpty)
          ClubNote(
            icon: LucideIcons.trophy,
            title: 'No scores yet',
            body: scope == _Scope.friends
                ? 'Add friends to compare your best rounds.'
                : 'Rounds scored ${scope == _Scope.club ? 'at ${course?.name ?? 'the club'}' : 'in ScoreCaddie'} over this time show up here.',
          )
        else ...[
          _Podium(entries: entries.take(3).toList(), title: '$when $where', count: entries.length, net: net),
          const SizedBox(height: 12),
          _YouCard(mine: mine, entries: entries, net: net, scope: scope, courseName: course?.name),
          if (entries.length > 3) ...[
            const SizedBox(height: 24),
            const FoH2('Rankings'),
            _Rankings(entries: entries.skip(3).toList(), me: me, showCourse: scope != _Scope.club),
          ],
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Each golfer’s best ${net ? 'net' : 'gross'} round ${scope == _Scope.club ? 'at ${course?.name ?? 'the club'}' : scope == _Scope.friends ? 'among you and your friends' : 'in Kenya'}'
              '${_period == TimePeriod.allTime ? '' : ' in the last ${_period == TimePeriod.thisWeek ? '7' : '30'} days'}, scored in ScoreCaddie.',
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ),
        ],
      ],
    );
  }
}

/// Friends | Club | Kenya.
class _ScopeControl extends StatelessWidget {
  const _ScopeControl({required this.selected, required this.onChanged});
  final _Scope selected;
  final ValueChanged<_Scope> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          for (final (s, label) in const [(_Scope.friends, 'Friends'), (_Scope.club, 'Club'), (_Scope.kenya, 'Kenya')])
            Expanded(
              child: Semantics(
                button: true,
                selected: s == selected,
                label: label,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (s == selected) return;
                    HapticFeedback.selectionClick();
                    onChanged(s);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: s == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                    child: Text(label, style: Fo.t(15, weight: s == selected ? FontWeight.w600 : FontWeight.w500, color: s == selected ? _segSelFg : null, height: 20 / 15)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, {required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: on,
        child: FoPress(
          label: label,
          onTap: () {
            if (on) return;
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? Fo.green : Ob.cardFill, borderRadius: BorderRadius.circular(16)),
            child: Text(label, style: Fo.t(15, weight: on ? FontWeight.w600 : FontWeight.w500, color: on ? Fo.onAccent : null)),
          ),
        ),
      );
}

/// "Net ▾": pick net or gross scores.
class _ScoringChip extends StatelessWidget {
  const _ScoringChip({required this.net, required this.onChanged});
  final bool net;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<bool>(
        tooltip: 'Scoring',
        initialValue: net,
        onSelected: onChanged,
        position: PopupMenuPosition.under,
        color: Fo.sheetCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        itemBuilder: (_) => [
          for (final (v, label, sub) in const [(true, 'Net', 'After handicap'), (false, 'Gross', 'Strokes taken')])
            PopupMenuItem(
              value: v,
              child: Row(children: [
                SizedBox(width: 22, child: v == net ? Icon(LucideIcons.check, size: 16, color: Fo.green) : null),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: Fo.t(17, height: 22 / 17)),
                  Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ]),
              ]),
            ),
        ],
        child: Semantics(
          button: true,
          label: 'Scoring: ${net ? 'net' : 'gross'}',
          excludeSemantics: true,
          child: Container(
            height: 32,
            padding: const EdgeInsets.only(left: 12, right: 10),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(net ? 'Net' : 'Gross', style: Fo.t(15, weight: FontWeight.w600)),
              const SizedBox(width: 4),
              Icon(LucideIcons.chevronDown, size: 14, color: Fo.sec),
            ]),
          ),
        ),
      );
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.e, {required this.size});
  final LeaderboardEntry e;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = e.avatarUrl;
    final letters = ColoredBox(
      color: _avatarColor(e.userId),
      child: Center(child: Text(_initials(e.displayName), style: Fo.t(size * .34, weight: FontWeight.w700, color: Colors.white, height: 1))),
    );
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url != null && url.isNotEmpty ? Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => letters) : letters,
      ),
    );
  }
}

// ── Podium ─────────────────────────────────────────────────────────────────

class _Podium extends StatelessWidget {
  const _Podium({required this.entries, required this.title, required this.count, required this.net});
  final List<LeaderboardEntry> entries;
  final String title;
  final int count;
  final bool net;

  @override
  Widget build(BuildContext context) {
    // Second, first, third, as on a real podium.
    final order = [if (entries.length > 1) 1, 0, if (entries.length > 2) 2];
    final players = count >= 50 ? 'Top 50 shown' : '$count ${count == 1 ? 'player' : 'players'}';
    final described = [
      for (final (i, e) in entries.indexed) '${_ordinal(e.rank ?? i + 1)} ${e.displayName}, ${net ? 'net' : 'gross'} ${e.score.round()}',
    ].join('; ');

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20)),
              const SizedBox(height: 1),
              Text('Best ${net ? 'net' : 'gross'} round · $players', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
          const SizedBox(height: 16),
          Semantics(
            label: described,
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (k, i) in order.indexed) ...[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(child: _Step(entries[i], place: i, net: net)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.e, {required this.place, required this.net});
  final LeaderboardEntry e;

  /// 0 for the winner.
  final int place;
  final bool net;

  @override
  Widget build(BuildContext context) {
    final first = place == 0;
    final ring = [_gold, _silver, _bronze][place];
    final size = first ? 56.0 : 44.0;
    final rank = e.rank ?? place + 1;
    return Column(children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring, width: 2)),
        child: _Avatar(e, size: size),
      ),
      const SizedBox(height: 6),
      Text(e.displayName.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
      Text('${net ? 'Net' : 'Gross'} ${e.score.round()}', style: Fo.t(13, color: Fo.sec, height: 18 / 13).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
      const SizedBox(height: 6),
      Container(
        height: const [78.0, 56.0, 40.0][place],
        padding: const EdgeInsets.only(top: 8),
        alignment: Alignment.topCenter,
        decoration: BoxDecoration(
          color: first ? Fo.green : Fo.fill,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14), bottom: Radius.circular(6)),
        ),
        child: Text('$rank', style: Fo.t(22, weight: FontWeight.w700, color: first ? Fo.onAccent : Fo.sec, height: 28 / 22)),
      ),
    ]);
  }
}

// ── You ────────────────────────────────────────────────────────────────────

class _YouCard extends StatelessWidget {
  const _YouCard({required this.mine, required this.entries, required this.net, required this.scope, required this.courseName});
  final LeaderboardEntry? mine;
  final List<LeaderboardEntry> entries;
  final bool net;
  final _Scope scope;
  final String? courseName;

  @override
  Widget build(BuildContext context) {
    final m = mine;
    final soft = Colors.white.withValues(alpha: .85);
    final String eyebrow, headline, line;
    int? rank;
    if (m == null) {
      eyebrow = 'You';
      headline = 'Not on this board yet';
      line = switch (scope) {
        _Scope.club => 'Score a round at ${courseName ?? 'the club'} and your best counts here.',
        _Scope.friends => 'Score a round and see how you stack up against your friends.',
        _Scope.kenya => 'Score a round and your best counts here.',
      };
    } else {
      rank = m.rank ?? entries.indexOf(m) + 1;
      final score = m.score.round();
      eyebrow = 'You · ${net ? 'Net' : 'Gross'} $score';
      final tied = entries.where((e) => e.rank == rank && e.userId != m.userId).length;
      // The place just above yours, and how many shots it would take.
      final above = entries.where((e) => (e.rank ?? 0) < rank! && e.rank != null).lastOrNull;
      if (rank == 1) {
        final next = entries.where((e) => (e.rank ?? 0) > 1).firstOrNull;
        headline = tied > 0 ? 'Tied for the lead' : next == null ? 'Top of the board' : 'Leading by ${next.score.round() - score}';
      } else if (above != null) {
        final gap = score - above.score.round();
        headline = '${tied > 0 ? 'Tied ${_ordinal(rank)}, ' : ''}$gap ${gap == 1 ? 'shot' : 'shots'} off ${_ordinal(above.rank!)}';
      } else {
        headline = _ordinal(rank);
      }
      line = 'Best round ${DateFormat('EEE d MMM').format(m.roundDate)}${m.courseName == null || scope == _Scope.club ? '' : ' at ${m.courseName}'}';
    }

    return Semantics(
      container: true,
      label: rank == null ? '$headline. $line' : 'You are ${_ordinal(rank)}. $headline. $line',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(begin: Alignment(-.6, -1), end: Alignment(.6, 1), colors: [_youTop, _youBottom]),
        ),
        child: Row(children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(18)),
            child: rank == null
                ? const Icon(LucideIcons.flag, size: 26, color: Colors.white)
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    FittedBox(child: Text('$rank', style: Fo.t(30, weight: FontWeight.w700, color: Colors.white, height: 32 / 30))),
                    Text(_ordinal(rank).replaceAll(RegExp(r'\d'), '').toUpperCase(), style: Fo.t(11, weight: FontWeight.w700, color: Colors.white, height: 13 / 11, spacing: .4)),
                  ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eyebrow, style: Fo.t(13, weight: FontWeight.w600, color: soft, height: 18 / 13)),
              const SizedBox(height: 2),
              Text(headline, style: Fo.t(20, weight: FontWeight.w700, color: Colors.white, height: 25 / 20)),
              const SizedBox(height: 2),
              Text(line, style: Fo.t(13, color: soft, height: 18 / 13)),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ── Rankings ───────────────────────────────────────────────────────────────

class _Rankings extends StatelessWidget {
  const _Rankings({required this.entries, required this.me, required this.showCourse});
  final List<LeaderboardEntry> entries;
  final String? me;
  final bool showCourse;

  @override
  Widget build(BuildContext context) {
    // The server adds your row after the top 50 when you're further down.
    final top = entries.where((e) => (e.rank ?? 0) <= 50 || e.userId != me).toList();
    final tail = entries.where((e) => (e.rank ?? 0) > 50 && e.userId == me).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(children: [
        for (final (i, e) in top.indexed)
          _Row(e, me: e.userId == me, line: i < top.length - 1 && e.userId != me && top[i + 1].userId != me, showCourse: showCourse),
        if (tail.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('•  •  •', style: Fo.t(13, color: Fo.sec))),
          for (final e in tail) _Row(e, me: true, line: false, showCourse: showCourse),
        ],
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.e, {required this.me, required this.line, required this.showCourse});
  final LeaderboardEntry e;
  final bool me;
  final bool line;
  final bool showCourse;

  @override
  Widget build(BuildContext context) {
    final hc = 'HC ${e.handicap.toStringAsFixed(1)}';
    final sub = [
      if (me) 'You',
      hc,
      if (showCourse && e.courseName != null) e.courseName! else DateFormat('EEE d MMM').format(e.roundDate),
    ].join(' · ');
    final row = Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(color: me ? Fo.tint : null, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        SizedBox(
          width: 26,
          child: Text('${e.rank ?? ''}', textAlign: TextAlign.center, style: Fo.t(17, weight: FontWeight.w600, color: me ? Fo.green : Fo.sec, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        const SizedBox(width: 10),
        _Avatar(e, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(border: line ? Border(bottom: BorderSide(color: Fo.sep, width: 0.5)) : null),
            child: Row(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: me ? FontWeight.w600 : FontWeight.w400, height: 22 / 17)),
                    const SizedBox(height: 1),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              Text('${e.score.round()}', style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
        ),
      ]),
    );
    // Demo golfers open a profile only when they have a demo history.
    final demo = e.userId.startsWith('demo-') && !DemoClub.isMember(e.userId);
    return Semantics(
      label: '${e.rank == null ? '' : '${_ordinal(e.rank!)}, '}${me ? 'you, ' : ''}${e.displayName}, ${e.score.round()}. $sub',
      excludeSemantics: true,
      button: !demo && !me,
      child: demo || me ? row : FoPress(onTap: () => context.push(Uri(path: '/player/${e.userId}', queryParameters: {'name': e.displayName}).toString()), child: row),
    );
  }
}
