import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import 'coach_dashboard_screen.dart' show nextOccurrence;
import 'coach_kit.dart';
import 'coach_session_share.dart';

/// Coach · Session, as on the design canvas: the photo behind the name, a
/// card for what's happening now (start, take the roll, end), the session in
/// figures, the players, what it's about and every date.
class SessionDetailsScreen extends ConsumerStatefulWidget {
  final String sessionId;
  const SessionDetailsScreen({super.key, required this.sessionId});

  @override
  ConsumerState<SessionDetailsScreen> createState() => _SessionDetailsScreenState();
}

class _SessionDetailsScreenState extends ConsumerState<SessionDetailsScreen> {
  static const _banner = 'assets/images/coach-session-banner.webp';

  /// Who's marked here, by date of the session, once loaded or changed.
  final Map<String, Set<String>> _present = {};
  final Set<String> _changed = {};
  bool _saving = false;

  /// Past the photo, the pinned buttons turn solid so they stay visible on cards.
  final _solid = ValueNotifier(false);

  @override
  void dispose() {
    _solid.dispose();
    super.dispose();
  }

  Set<String>? _rollFor(SessionOccurrence o) {
    if (_present.containsKey(o.id)) return _present[o.id];
    final a = ref.watch(sessionAttendanceProvider(o.id));
    final list = a.valueOrNull;
    if (list == null) return null;
    return _present[o.id] = {
      for (final x in list)
        if (x.isPresent) x.playerId,
    };
  }

  Future<bool> _saveRoll(SessionOccurrence o, List<SessionEnrollment> players) async {
    final present = _present[o.id];
    if (present == null) return true;
    setState(() => _saving = true);
    try {
      await ref
          .read(coachingServiceProvider)
          .saveAttendance(
            occurrenceId: o.id,
            attendanceData: [
              for (final e in players) {'player_id': e.playerId, 'is_present': present.contains(e.playerId)},
            ],
          );
      _changed.remove(o.id);
      ref.invalidate(sessionAttendanceProvider(o.id));
      return true;
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn’t save the roll: $e');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionsAsync = ref.watch(coachSessionsProvider);
    final session = sessionsAsync.valueOrNull?.where((s) => s.id == widget.sessionId).firstOrNull;
    final occurrences = ref.watch(sessionOccurrencesProvider(widget.sessionId)).valueOrNull ?? const <SessionOccurrence>[];
    final enrollAsync = ref.watch(sessionEnrollmentsProvider(widget.sessionId));
    final players = (enrollAsync.valueOrNull ?? const <SessionEnrollment>[]).where((e) => e.status != 'cancelled').toList();
    final top = MediaQuery.paddingOf(context).top;

    final live = occurrences.where((o) => o.status == 'in_progress').firstOrNull;
    final done = occurrences.where((o) => o.status == 'completed').toList();
    final upcoming = occurrences.where((o) => o.status == 'upcoming').toList();
    final today = upcoming.where((o) => DateUtils.isSameDay(o.date, DateTime.now())).firstOrNull;
    final rollOf = live ?? done.lastOrNull;

    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            if (n.depth == 0) _solid.value = n.metrics.pixels > 220;
            return false;
          },
          child: FoPhotoPage(
            banner: _banner,
            fullScrim: false,
            gap: 190,
            tail: 380,
            fade: 200,
            stripLead: 120,
            onRefresh: () async {
              ref.invalidate(coachSessionsProvider);
              ref.invalidate(sessionOccurrencesProvider(widget.sessionId));
              ref.invalidate(sessionEnrollmentsProvider(widget.sessionId));
            },
            hero: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 44 + 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          session?.name ?? (sessionsAsync.isLoading ? '' : 'Session'),
                          style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -.4, shadows: Fo.photoShadow),
                        ),
                      ),
                      if (session != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          [sessionDays(session).split(' · ').first, _span(session.startTime, session.durationMinutes)].where((e) => e.isNotEmpty).join(' · '),
                          style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15, shadows: Fo.photoShadow),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 60),
                child: session == null
                    ? (sessionsAsync.isLoading
                          ? const Padding(
                              padding: EdgeInsets.all(40),
                              child: Center(child: CupertinoActivityIndicator()),
                            )
                          : const CoachEmpty('This session isn’t available any more'))
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body(session, players, enrollAsync.isLoading, occurrences, live, today, upcoming, rollOf)),
              ),
            ],
          ),
        ),
        Positioned(
          top: top + 12,
          left: 16,
          right: 16,
          child: ValueListenableBuilder<bool>(
            valueListenable: _solid,
            builder: (context, solid, _) {
              Widget button(IconData icon, String label, VoidCallback onTap) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: solid ? FoRoundButton(icon, label, onTap, key: const ValueKey('solid')) : FoGlassButton(icon: icon, label: label, onTap: onTap, key: const ValueKey('glass')),
              );
              return Row(
                children: [
                  button(LucideIcons.chevronLeft, 'Back to Sessions', () => context.pop()),
                  const Spacer(),
                  if (session != null) ...[
                    button(LucideIcons.share, 'Share session', () => shareSession(context, ref, session)),
                    if (session.status != 'cancelled') ...[
                      const SizedBox(width: 10),
                      button(LucideIcons.pencil, 'Edit session', () => context.push('/coach/session/${session.id}/edit', extra: session)),
                    ],
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _body(
    CoachingSession s,
    List<SessionEnrollment> players,
    bool loadingPlayers,
    List<SessionOccurrence> occurrences,
    SessionOccurrence? live,
    SessionOccurrence? today,
    List<SessionOccurrence> upcoming,
    SessionOccurrence? rollOf,
  ) {
    final paid = players.where((e) => e.paymentStatus == 'fully_paid').length;
    final due = players.fold<double>(0, (a, e) => a + (s.pricePerSession - e.amountPaid).clamp(0, double.infinity));
    final left = s.maxPlayers - players.length;
    final total = s.weeks > 0 ? s.weeks : 1;
    final now = DateTime.now();
    final week = now.isBefore(s.startDate) ? 0 : (now.difference(s.startDate).inDays ~/ 7 + 1).clamp(1, total);
    final roll = rollOf == null ? null : _rollFor(rollOf);

    return [
      _statusCard(s, players, live, today, roll),
      const SizedBox(height: 12),
      FoStats([
        FoStat('Booked', '${players.length}', left <= 0 ? 'Full' : '$left ${left == 1 ? 'seat' : 'seats'} left', Fo.green, unit: '/ ${s.maxPlayers}'),
        FoStat('Paid', '$paid', due > 0 ? '${kes(due)} due' : 'All paid', Fo.orange, unit: '/ ${players.length}'),
        FoStat('Week', '$week', 'Ends ${DateFormat('d MMM').format(s.endDate)}', Fo.blue, unit: '/ $total'),
      ]),
      const SizedBox(height: 28),
      if (rollOf != null && roll != null && players.isNotEmpty) ...[_roll(s, rollOf, players, roll, live: live != null), const SizedBox(height: 28)],
      if (live == null) ...[
        CoachHeading('Players', tone: FoTone.blue, icon: LucideIcons.users, note: players.isEmpty ? null : '${players.length} booked'),
        const SizedBox(height: 10),
        if (loadingPlayers && players.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CupertinoActivityIndicator()),
          )
        else if (players.isEmpty)
          CoachEmpty('Nobody has booked yet', body: 'Share the session to fill it.', action: 'Share', onAction: () => shareSession(context, ref, s))
        else
          CoachRows([
            for (var i = 0; i < players.length; i++)
              CoachPersonRow(
                name: players[i].playerName ?? 'Student',
                url: players[i].playerAvatar,
                subtitle: 'Booked ${DateFormat('d MMM').format(players[i].enrolledAt)}',
                trailing: players[i].paymentStatus == 'fully_paid'
                    ? CoachBadge('Paid', color: Fo.green)
                    : CoachBadge('Owes ${coachKes.format((s.pricePerSession - players[i].amountPaid).clamp(0, double.infinity))}', color: Fo.orange),
                onTap: () => context.push('/coach/student/${players[i].playerId}'),
                last: i == players.length - 1,
              ),
          ]),
        const SizedBox(height: 28),
      ],
      ..._about(s),
      CoachHeading('Dates', tone: FoTone.violet, icon: LucideIcons.calendarDays, note: '${upcoming.length} to go'),
      const SizedBox(height: 10),
      if (occurrences.isEmpty) const CoachEmpty('No dates yet') else FoList([for (final o in occurrences) _dateRow(s, o)]),
    ];
  }

  // ── what's happening now ──────────────────────────────────────────────

  Widget _statusCard(CoachingSession s, List<SessionEnrollment> players, SessionOccurrence? live, SessionOccurrence? today, Set<String>? roll) {
    if (s.status == 'cancelled') {
      return const CoachEmpty('This session was cancelled', body: 'Players can’t book it any more.');
    }
    if (live != null) {
      final here = roll?.length ?? 0;
      return FoGradCard(
        tone: FoTone.pink,
        label: 'Session on now, $here of ${players.length} here',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: .3), spreadRadius: 4)],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'On now${_hm(live.startTime).isEmpty ? '' : ' · started ${_hm(live.startTime)}'}',
                  style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .95), height: 20 / 15),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '$here of ${players.length} here',
              style: Fo.t(30, weight: FontWeight.w700, color: Colors.white, height: 38 / 30, spacing: -.2),
            ),
            const SizedBox(height: 2),
            Text(
              'Tap a player to mark them. The roll locks when you end the session.',
              style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
            ),
            const SizedBox(height: 14),
            CoachCardButtons(
              tone: FoTone.pink,
              primary: 'End session',
              onPrimary: _saving
                  ? null
                  : () async {
                      if (!await _saveRoll(live, players)) return;
                      if (mounted) await setOccurrenceLive(context, ref, live, start: false);
                    },
              secondary: _saving ? 'Saving…' : 'Save roll',
              onSecondary: _saving
                  ? null
                  : () async {
                      if (await _saveRoll(live, players) && mounted) TopNotification.showSuccess(context, 'Roll saved');
                    },
            ),
          ],
        ),
      );
    }
    if (today != null) {
      return FoGradCard(
        tone: FoTone.green,
        label: 'Today at ${_hm(today.startTime ?? s.startTime)}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Today',
              style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15),
            ),
            const SizedBox(height: 6),
            Text(
              'Starts at ${_hm(today.startTime ?? s.startTime)}',
              style: Fo.t(30, weight: FontWeight.w700, color: Colors.white, height: 38 / 30, spacing: -.2),
            ),
            const SizedBox(height: 2),
            Text(
              'Starting tells your players you’re on, and opens the roll.',
              style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
            ),
            const SizedBox(height: 14),
            CoachCardButtons(
              tone: FoTone.green,
              primary: 'Start session',
              onPrimary: () => setOccurrenceLive(context, ref, today, start: true),
              secondary: 'Share',
              onSecondary: () => shareSession(context, ref, s),
            ),
          ],
        ),
      );
    }
    final next = nextOccurrence(s);
    return FoGradCard(
      tone: sessionTone(s),
      label: next == null ? 'No more dates' : 'Next on ${DateFormat('EEEE d MMMM').format(next)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            next == null ? sessionProgress(s) : 'Next',
            style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15),
          ),
          const SizedBox(height: 6),
          Text(
            next == null ? 'No more dates' : DateFormat('EEE d MMM · HH:mm').format(next),
            style: Fo.t(30, weight: FontWeight.w700, color: Colors.white, height: 38 / 30, spacing: -.2),
          ),
          const SizedBox(height: 2),
          Text(
            [sessionKind(s), sessionArea(s), if (s.location.isNotEmpty && s.location != sessionArea(s)) s.location].join(' · '),
            style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
          ),
          const SizedBox(height: 14),
          CoachCardButtons(
            tone: sessionTone(s),
            primary: 'Share the session',
            onPrimary: () => shareSession(context, ref, s),
            secondary: next == null ? null : 'Add to calendar',
            onSecondary: next == null ? null : () => _addToCalendar(s, next),
          ),
        ],
      ),
    );
  }

  // ── the roll ──────────────────────────────────────────────────────────

  Widget _roll(CoachingSession s, SessionOccurrence o, List<SessionEnrollment> players, Set<String> present, {required bool live}) {
    final changed = _changed.contains(o.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CoachHeading(
          live ? 'Who’s here' : 'Last roll',
          tone: FoTone.green,
          icon: LucideIcons.userCheck,
          note: live ? 'Tap to mark' : '${DateFormat('EEE d MMM').format(o.date)} · ${present.length} of ${players.length}',
        ),
        const SizedBox(height: 10),
        CoachRows([for (var i = 0; i < players.length; i++) _rollRow(s, o, players[i], present, live: live, last: i == players.length - 1)]),
        if (!live && changed) ...[
          const SizedBox(height: 12),
          FoPress(
            onTap: _saving
                ? null
                : () async {
                    if (await _saveRoll(o, players) && mounted) TopNotification.showSuccess(context, 'Roll saved');
                  },
            label: 'Save roll',
            child: Container(
              height: 50,
              decoration: BoxDecoration(color: Fo.green, borderRadius: BorderRadius.circular(25)),
              child: Center(
                child: Text(
                  _saving ? 'Saving…' : 'Save roll · ${present.length} here',
                  style: Fo.t(17, weight: FontWeight.w600, color: Fo.onAccent),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _rollRow(CoachingSession s, SessionOccurrence o, SessionEnrollment e, Set<String> present, {required bool live, required bool last}) {
    final here = present.contains(e.playerId);
    final owes = e.paymentStatus != 'fully_paid';
    return Semantics(
      checked: here,
      child: CoachPersonRow(
        name: e.playerName ?? 'Student',
        url: e.playerAvatar,
        subtitle: rollSubtitle(here: here, live: live),
        last: last,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (owes) ...[CoachBadge('Owes ${coachKes.format((s.pricePerSession - e.amountPaid).clamp(0, double.infinity))}', color: Fo.orange), const SizedBox(width: 10)],
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: here ? FoTone.green.gradient : null,
                border: here ? null : Border.all(color: Fo.chev, width: 2),
              ),
              child: here ? const Icon(LucideIcons.check, size: 17, color: Colors.white) : null,
            ),
          ],
        ),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            here ? present.remove(e.playerId) : present.add(e.playerId);
            _changed.add(o.id);
          });
        },
      ),
    );
  }

  // ── about ─────────────────────────────────────────────────────────────

  List<Widget> _about(CoachingSession s) {
    final terms = switch (s.paymentTerms) {
      'upfront' => 'Pay upfront',
      'post' => 'Pay after',
      'split' => 'Half and half',
      _ => null,
    };
    final level = s.targetSkillLevel.trim();
    final chips = [
      if (level.isNotEmpty && level.toLowerCase() != 'all') level else 'All levels',
      sessionArea(s),
      '${kes(s.pricePerSession)} a session',
      ?terms,
      '${s.durationMinutes} min',
    ].where((c) => c.isNotEmpty).toList();
    final about = s.description?.trim() ?? '';
    return [
      const CoachHeading('About'),
      const SizedBox(height: 10),
      CoachCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (about.isNotEmpty) ...[Text(about, style: Fo.t(17, height: 24 / 17)), const SizedBox(height: 12)],
            Wrap(spacing: 8, runSpacing: 8, children: [for (final c in chips) CoachBadge(c, color: Fo.sec, height: 28)]),
            if (s.location.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  FoCrest(s.location, size: 24, radius: 6),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(s.location, style: Fo.t(15, height: 20 / 15)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 28),
    ];
  }

  // ── dates ─────────────────────────────────────────────────────────────

  FoRow _dateRow(CoachingSession s, SessionOccurrence o) {
    final live = o.status == 'in_progress';
    final done = o.status == 'completed';
    final cancelled = o.status == 'cancelled';
    Widget action(String label, Color color, VoidCallback onTap) => CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(44, 44),
      onPressed: onTap,
      child: Text(
        label,
        style: Fo.t(17, weight: FontWeight.w600, color: color),
      ),
    );
    final dayStarted = !o.date.isAfter(DateTime.now());
    return FoRow(
      DateFormat('EEE d MMM').format(o.date),
      tone: live ? FoTone.pink : (done ? FoTone.green : (cancelled ? FoTone.grey : FoTone.violet)),
      icon: live ? LucideIcons.radio : (done ? LucideIcons.check : (cancelled ? LucideIcons.x : LucideIcons.calendar)),
      subtitle: [_span(o.startTime ?? s.startTime, s.durationMinutes, end: o.endTime), if (live) 'on now', if (cancelled) 'cancelled'].where((e) => e.isNotEmpty).join(' · '),
      trailing: o.status == 'upcoming'
          ? (dayStarted
                ? action('Start', Fo.green, () => setOccurrenceLive(context, ref, o, start: true))
                : IconButton(
                    tooltip: 'Add to calendar',
                    onPressed: () => _addToCalendar(s, _at(o, s)),
                    icon: Icon(LucideIcons.calendarPlus, color: Fo.sec, size: 20),
                  ))
          : live
          ? action('End', Fo.destructive, () => setOccurrenceLive(context, ref, o, start: false))
          : const SizedBox.shrink(),
    );
  }

  static DateTime _at(SessionOccurrence o, CoachingSession s) {
    final p = (o.startTime ?? s.startTime).split(':');
    return DateTime(o.date.year, o.date.month, o.date.day, int.tryParse(p.first) ?? 0, p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
  }

  void _addToCalendar(CoachingSession s, DateTime start) {
    Add2Calendar.addEvent2Cal(
      Event(
        title: s.name,
        description: 'Coaching session${s.location.isEmpty ? '' : ' at ${s.location}'}',
        location: s.location,
        startDate: start,
        endDate: start.add(Duration(minutes: s.durationMinutes)),
      ),
    );
  }
}

/// A player's line on the roll. While the session runs a missing player may
/// still turn up; once it's over they simply weren't there.
String rollSubtitle({required bool here, required bool live}) => here ? 'Here' : (live ? 'Not here yet' : 'Not here');

String _hm(String? t) => t == null || t.length < 5 ? '' : t.substring(0, 5);

/// "17:30 to 19:00".
String _span(String? start, int minutes, {String? end}) {
  final s = _hm(start);
  if (s.isEmpty) return '';
  var e = _hm(end);
  if (e.isEmpty) {
    final p = s.split(':');
    e = DateFormat.Hm().format(DateTime(2000, 1, 1, int.parse(p[0]), int.parse(p[1])).add(Duration(minutes: minutes)));
  }
  return '$s to $e';
}

/// Starts or ends one date of a session, after the coach confirms.
Future<void> setOccurrenceLive(BuildContext context, WidgetRef ref, SessionOccurrence occurrence, {required bool start}) async {
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(start ? 'Start the session?' : 'End the session?'),
      content: Text(start ? 'Your players get a heads-up that you’re starting.' : 'The roll is locked in once you end it.'),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not yet')),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: Text(start ? 'Start' : 'End')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await ref.read(coachingServiceProvider).updateOccurrenceStatus(occurrence.id, start ? 'in_progress' : 'completed');
    ref.invalidate(sessionOccurrencesProvider(occurrence.sessionId));
    ref.invalidate(coachSessionsProvider);
  } catch (e) {
    if (context.mounted) TopNotification.showError(context, 'Couldn\'t ${start ? 'start' : 'end'} the session: $e');
  }
}
