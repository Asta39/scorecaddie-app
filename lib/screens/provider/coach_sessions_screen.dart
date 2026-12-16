import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import 'coach_dashboard_screen.dart' show nextOccurrence;
import 'coach_kit.dart';
import 'coach_session_share.dart';

enum _Filter { running, past, cancelled }

/// Coach · Sessions, as on the design canvas: a photo behind the title, the
/// session on today on a green card, seats and money in figures, then a card
/// for each session.
class CoachSessionsScreen extends ConsumerStatefulWidget {
  const CoachSessionsScreen({super.key});

  @override
  ConsumerState<CoachSessionsScreen> createState() => _CoachSessionsScreenState();
}

class _CoachSessionsScreenState extends ConsumerState<CoachSessionsScreen> {
  static const _banner = 'assets/images/coach-sessions-banner.webp';
  _Filter _filter = _Filter.running;

  static bool _isRunning(CoachingSession s) => s.status == 'active' || s.status == 'full';

  Future<void> _refresh() async {
    ref.invalidate(coachSessionsProvider);
    ref.invalidate(coachStudentsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coachSessionsProvider);
    final sessions = async.valueOrNull ?? const <CoachingSession>[];
    final students = ref.watch(coachStudentsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final running = sessions.where(_isRunning).toList();
    final past = sessions.where((s) => s.status == 'completed').toList();
    final cancelled = sessions.where((s) => s.status == 'cancelled').toList();
    final seats = running.fold(0, (a, s) => a + s.maxPlayers);
    final taken = running.fold(0, (a, s) => a + s.enrollmentCount);

    final now = DateTime.now();
    final today = [
      for (final s in running)
        if (nextOccurrence(s) case final at? when DateUtils.isSameDay(at, now)) (s, at),
    ]..sort((a, b) => a.$2.compareTo(b.$2));

    final shown = switch (_filter) {
      _Filter.running => running,
      _Filter.past => past,
      _Filter.cancelled => cancelled,
    }
      ..sort((a, b) => _filter == _Filter.running
          ? (nextOccurrence(a) ?? a.startDate).compareTo(nextOccurrence(b) ?? b.startDate)
          : b.startDate.compareTo(a.startDate));

    final price = {for (final s in sessions) s.id: s.pricePerSession};
    final owing = <String, double>{};
    for (final e in students) {
      if (e['payment_status'] == 'fully_paid' || e['status'] == 'cancelled') continue;
      final due = ((price[e['session_id']] ?? 0) - ((e['amount_paid'] as num?)?.toDouble() ?? 0));
      if (due > 0) owing.update('${e['player_id']}', (v) => v + due, ifAbsent: () => due);
    }
    final owed = owing.values.fold<double>(0, (a, v) => a + v);
    final players = {for (final e in students) e['player_id']}.length;

    final line = running.isEmpty ? 'Nothing running right now' : '${running.length} running · $taken of $seats seats filled';

    return FoPhotoPage(
      banner: _banner,
      gap: 70,
      onRefresh: _refresh,
      hero: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FoPhotoTitle('Sessions', actions: [
          FoGlassButton(icon: LucideIcons.plus, label: 'New session', onTap: () => context.push('/create-session')),
        ]),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(line, style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15, shadows: Fo.photoShadow)),
        ),
      ]),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CoachTabs<_Filter>(
              options: [
                (_Filter.running, 'Running · ${running.length}'),
                (_Filter.past, 'Past · ${past.length}'),
                (_Filter.cancelled, 'Cancelled · ${cancelled.length}'),
              ],
              selected: _filter,
              onChanged: (f) => setState(() => _filter = f),
            ),
            const SizedBox(height: 24),
            if (_filter == _Filter.running && today.isNotEmpty) ...[
              _onToday(today.first.$1, today.first.$2, students),
              const SizedBox(height: 24),
            ],
            if (_filter == _Filter.running && running.isNotEmpty) ...[
              FoStats([
                FoStat('Seats filled', '$taken', seats == 0 ? '' : '${(taken * 100 / seats).round()}% full', Fo.green, unit: '/ $seats'),
                FoStat('Students', '$players', 'Across sessions', Fo.blue),
                FoStat('Owed', kesShort(owed), owing.isEmpty ? 'All paid up' : 'KES, ${owing.length} ${owing.length == 1 ? 'player' : 'players'}', Fo.orange),
              ]),
              const SizedBox(height: 24),
            ],
            CoachHeading(
              switch (_filter) {
                _Filter.running => 'Running',
                _Filter.past => 'Past',
                _Filter.cancelled => 'Cancelled',
              },
              note: shown.isEmpty ? null : '${shown.length} ${shown.length == 1 ? 'session' : 'sessions'}',
            ),
            const SizedBox(height: 10),
            if (async.isLoading && sessions.isEmpty)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
            else if (async.hasError && sessions.isEmpty)
              const CoachEmpty('Couldn’t load your sessions', body: 'Pull down to try again.')
            else if (shown.isEmpty)
              switch (_filter) {
                _Filter.running => CoachEmpty('No sessions running', body: 'Create one and players can book it.', action: 'New session', onAction: () => context.push('/create-session')),
                _Filter.past => const CoachEmpty('No finished sessions yet'),
                _Filter.cancelled => const CoachEmpty('Nothing cancelled'),
              }
            else
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                CoachSessionCard(shown[i], onTap: () => context.push('/coach/session/${shown[i].id}')),
              ],
          ]),
        ),
      ],
    );
  }

  /// The session on today: when, where, a seat for each player, paid ones white.
  Widget _onToday(CoachingSession s, DateTime at, List<Map<String, dynamic>> students) {
    final booked = students.where((e) => e['session_id'] == s.id && e['status'] != 'cancelled').toList();
    final paid = booked.where((e) => e['payment_status'] == 'fully_paid').length;
    final full = s.enrollmentCount >= s.maxPlayers;
    final sub = [sessionArea(s), if (sessionProgress(s).startsWith('Week')) sessionProgress(s)].where((e) => e.isNotEmpty).join(' · ');
    return FoGradCard(
      tone: FoTone.green,
      label: 'On today, ${s.name} at ${DateFormat.Hm().format(at)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('On today · ${DateFormat.Hm().format(at)}', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15))),
          CoachGlassBadge(full ? 'Full' : '${s.maxPlayers - s.enrollmentCount} seats left'),
        ]),
        const SizedBox(height: 14),
        Text(s.name, style: Fo.t(26, weight: FontWeight.w700, color: Colors.white, height: 33 / 26, spacing: -.2)),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(sub, style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15)),
        ],
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text('${s.enrollmentCount} of ${s.maxPlayers} seats', style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .9)))),
          Text('$paid paid', style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .9))),
        ]),
        const SizedBox(height: 6),
        if (s.maxPlayers > 0 && s.maxPlayers <= 24)
          Row(children: [
            for (var i = 0; i < s.maxPlayers; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: i < paid ? Colors.white : Colors.white.withValues(alpha: i < s.enrollmentCount ? .45 : .2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ])
        else
          CoachBar(s.maxPlayers == 0 ? 0 : s.enrollmentCount / s.maxPlayers, tone: FoTone.grey, track: Colors.white.withValues(alpha: .2)),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: FoTone.green,
          primary: 'Open session',
          onPrimary: () => context.push('/coach/session/${s.id}'),
          secondary: 'Share',
          onSecondary: () => shareSession(context, ref, s),
        ),
      ]),
    );
  }
}
