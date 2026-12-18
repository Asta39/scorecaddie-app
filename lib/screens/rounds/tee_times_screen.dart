import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/reciprocal/reciprocal_models.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/reciprocal_pass.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// When a booking tees off; tolerates "7:30", "07:30" and "07:30:00".
DateTime teeDateTime(CasualTeeTimeBooking b) => b.startsAt;

/// Your tee times: what's coming up, with calendar and cancel, then the
/// ones gone by, with the score when you played and kept it on ScoreCaddie.
class TeeTimesScreen extends ConsumerWidget {
  const TeeTimesScreen({super.key});

  static const _destructive = ObColor(Color(0xFFDC2626), Color(0xFFFF453A));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(casualTeeTimeBookingsProvider);
    final rounds = ref.watch(roundsProvider).valueOrNull ?? const <db.Round>[];
    final now = DateTime.now();
    final all = async.valueOrNull ?? const <CasualTeeTimeBooking>[];
    final upcoming = all.where((b) => !b.isCancelled && b.startsAt.isAfter(now)).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final past = all.where((b) => !upcoming.contains(b)).toList()..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    // Each booking's reciprocal pass, the live one first if there were two.
    final passes = <String, ReciprocalPass>{};
    for (final p in ref.watch(myReciprocalPassesProvider).valueOrNull ?? const <ReciprocalPass>[]) {
      final id = p.bookingId;
      if (id != null && (passes[id] == null || (!passes[id]!.isLive(now) && p.isLive(now)))) passes[id] = p;
    }

    return FoPage(
      onRefresh: () async {
        ref.invalidate(casualTeeTimeBookingsProvider);
        ref.invalidate(myReciprocalPassesProvider);
      },
      actions: [FoRoundButton(LucideIcons.plus, 'Book a tee time', () => context.push('/book-tee-time'))],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Semantics(header: true, child: Text('My tee times', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
        ),
        const SizedBox(height: 28),
        _h2('Coming up'),
        if (async.isLoading && all.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (async.hasError && all.isEmpty)
          _note('Couldn’t load your tee times. Pull down to try again.')
        else if (upcoming.isEmpty)
          _note('Nothing booked yet.', action: 'Book a tee time', onAction: () => context.push('/book-tee-time'))
        else
          for (var i = 0; i < upcoming.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _NextCard(booking: upcoming[i], pass: passes[upcoming[i].id], onCancel: () => _confirmCancel(context, ref, upcoming[i], passes[upcoming[i].id])),
          ],
        if (past.isNotEmpty) ...[
          const SizedBox(height: 28),
          _h2('Past'),
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: ColoredBox(
              color: Ob.cardFill,
              child: Column(children: [
                for (var i = 0; i < past.length; i++) _pastRow(context, past[i], _playedRound(past[i], rounds), last: i == past.length - 1),
              ]),
            ),
          ),
        ],
      ],
    );
  }

  static String _norm(String n) => n.toLowerCase().replaceAll(RegExp(r'\b(golf|country|club)\b'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// The round scored at that club on that day, if there is one.
  static db.Round? _playedRound(CasualTeeTimeBooking b, List<db.Round> rounds) {
    if (b.isCancelled) return null;
    final club = _norm(b.courseName);
    return rounds.where((r) => DateUtils.isSameDay(r.playedAt, b.bookingDate) && _norm(r.courseName) == club).firstOrNull;
  }

  Widget _pastRow(BuildContext context, CasualTeeTimeBooking b, db.Round? round, {required bool last}) {
    final time = DateFormat('HH:mm').format(b.startsAt);
    final sub = b.isCancelled ? '$time · Cancelled' : (round != null ? '$time · Played, ${round.totalScore}' : time);
    return Semantics(
      button: round != null,
      label: '${DateFormat('EEEE d MMMM').format(b.startsAt)}, ${b.courseName}, $sub',
      excludeSemantics: true,
      child: InkWell(
        onTap: round == null ? null : () => context.push('/round/${round.id}'),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            Container(
              width: 40,
              height: 44,
              decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(10)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(DateFormat('EEE').format(b.startsAt), style: Fo.t(11, weight: FontWeight.w600, color: Fo.sec, height: 13 / 11)),
                Text('${b.startsAt.day}', style: Fo.t(17, weight: FontWeight.w700, height: 20 / 17)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(b.courseName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, color: b.isCancelled ? Fo.sec : null, height: 22 / 17)),
                      const SizedBox(height: 1),
                      Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                    ]),
                  ),
                  if (round != null) ...[
                    const SizedBox(width: 8),
                    Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context, WidgetRef ref, CasualTeeTimeBooking b, ReciprocalPass? pass) async {
    final when = '${DateFormat('EEE d MMM').format(b.startsAt)} at ${DateFormat('HH:mm').format(b.startsAt)}';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Cancel this booking?',
        footer: Row(children: [
          Expanded(child: FoPill(label: 'Keep it', background: Fo.tint, foreground: Fo.green, onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: FoPill(label: 'Cancel booking', background: Fo.fill, foreground: _destructive, onTap: () => Navigator.pop(ctx, true))),
        ]),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '$when at ${b.courseName}. The time opens up for other golfers.'
              '${pass != null && pass.isLive(DateTime.now()) ? ' Your reciprocal pass is cancelled too, so the visit doesn’t count.' : ''}',
              style: Fo.t(17, height: 22 / 17),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await cancelTeeTime(ref, b);
      if (context.mounted) TopNotification.showSuccess(context, 'Cancelled your $when tee time');
    } catch (e) {
      debugPrint('Cancel tee time: $e');
      if (context.mounted) TopNotification.showError(context, 'Couldn’t cancel. Check your connection and try again.');
    }
  }

  Widget _h2(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Semantics(header: true, child: Text(text, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
      );

  Widget _note(String text, {String? action, VoidCallback? onAction}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          if (action != null) ...[
            const SizedBox(height: 12),
            FoPill(label: action, height: 44, fontSize: 15, background: Fo.green, foreground: const ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02)), onTap: onAction),
          ],
        ]),
      );
}

/// A booking still to come: when, where, who, then calendar and cancel.
class _NextCard extends StatelessWidget {
  const _NextCard({required this.booking, required this.onCancel, this.pass});
  final CasualTeeTimeBooking booking;

  /// The reciprocal pass that came with it, at a partner club.
  final ReciprocalPass? pass;
  final VoidCallback onCancel;

  static const _destructive = ObColor(Color(0xFFDC2626), Color(0xFFFF453A));

  String _inDays(DateTime t) {
    final today = DateUtils.dateOnly(DateTime.now());
    final days = DateUtils.dateOnly(t).difference(today).inDays;
    return switch (days) { 0 => 'today', 1 => 'tomorrow', _ => 'in $days days' };
  }

  String _who(List<TeeTimePlayer> ps) {
    final others = ps.where((p) => !p.isYou).toList();
    if (others.isEmpty) return 'Just you';
    if (others.length == 1) return 'You and ${others.first.name}';
    final firsts = [for (final p in others) p.name.split(' ').first];
    return 'You, ${firsts.sublist(0, firsts.length - 1).join(', ')} and ${firsts.last}';
  }

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final t = b.startsAt;
    final ps = b.players;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          label: '${DateFormat('EEEE d MMMM').format(t)} at ${DateFormat('HH:mm').format(t)}, ${b.courseName}, ${_inDays(t)}',
          excludeSemantics: true,
          child: Row(children: [
            Container(
              width: 56,
              height: 60,
              decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(DateFormat('EEE').format(t), style: Fo.t(13, weight: FontWeight.w600, color: Fo.green, height: 16 / 13)),
                Text('${t.day}', style: Fo.t(24, weight: FontWeight.w700, color: Fo.green, height: 28 / 24)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(DateFormat('HH:mm').format(t), style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28)),
                const SizedBox(height: 2),
                Text('${b.courseName} · ${_inDays(t)}', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
              ]),
            ),
          ]),
        ),
        if (ps.isNotEmpty) ...[
          const SizedBox(height: 16),
          Semantics(
            label: _who(ps),
            excludeSemantics: true,
            child: Row(children: [
              SizedBox(
                width: 32 + 24.0 * (ps.length.clamp(1, 4) - 1),
                height: 32,
                child: Stack(children: [
                  for (var i = 0; i < ps.length && i < 4; i++)
                    Positioned(
                      left: 24.0 * i,
                      child: Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, border: i == 0 ? null : Border.all(color: Ob.cardFill, width: 2)),
                        child: _face(ps[i], i == 0 ? 32 : 28),
                      ),
                    ),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(_who(ps), maxLines: 2, style: Fo.t(15, color: Fo.sec, height: 20 / 15))),
            ]),
          ),
        ],
        if (pass case final p?) ...[
          const SizedBox(height: 16),
          ReciprocalPassStrip(pass: p),
        ],
        const SizedBox(height: 16),
        Container(height: 1, color: Fo.sep),
        const SizedBox(height: 16),
        Row(children: [
          Semantics(
            button: true,
            label: 'Add to calendar',
            excludeSemantics: true,
            child: FoPress(
              onTap: () => Add2Calendar.addEvent2Cal(Event(
                title: 'Golf at ${b.courseName}',
                location: b.courseName,
                startDate: t,
                endDate: t.add(const Duration(hours: 4, minutes: 30)),
              )),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(17)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(LucideIcons.calendarPlus, size: 16, color: Fo.green),
                  const SizedBox(width: 6),
                  Text('Add to calendar', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
                ]),
              ),
            ),
          ),
          const Spacer(),
          Semantics(
            button: true,
            label: 'Cancel booking',
            excludeSemantics: true,
            child: FoPress(
              onTap: onCancel,
              child: SizedBox(height: 34, child: Center(child: Text('Cancel booking', style: Fo.t(15, color: _destructive)))),
            ),
          ),
        ]),
      ]),
    );
  }

  /// A photo when there is one, else initials on the soft green.
  Widget _face(TeeTimePlayer p, double size) {
    final url = p.avatarUrl;
    if (url != null && url.isNotEmpty) return ProfileImage(url: url, name: p.name, size: size, isCircle: true);
    final parts = p.name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final ini = parts.isEmpty ? '?' : (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
    // The soft green is see-through, so lay it on the card colour to hide the face behind.
    return DecoratedBox(
      decoration: BoxDecoration(color: Ob.cardFill, shape: BoxShape.circle),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Fo.tint, shape: BoxShape.circle),
        child: Text(ini, style: Fo.t(ini.length > 1 ? 12 : 13, weight: FontWeight.w600, color: Fo.green)),
      ),
    );
  }
}
