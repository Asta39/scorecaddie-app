import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/app_config.dart';
import '../../core/models/coaching_model.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';
import '../provider/coach_dashboard_screen.dart' show nextOccurrence;
import 'session_row.dart' show FoRowsCard;

const _coachTop = Color(0xFF45C6DC);
const _coachBottom = Color(0xFF178EA4);
const _coachText = ObColor(Color(0xFF127F93), Color(0xFF45C6DC));
const _orangeText = ObColor(Color(0xFFB25000), Color(0xFFFF9F0A));
const _warn = ObColor(Color(0xFFC2410C), Color(0xFFFF7A45));
const _avatarColors = [Color(0xFF178EA4), Color(0xFFEE7A00), Color(0xFF4D4AC8), Color(0xFFE5304F), Color(0xFFAF52DE), Color(0xFF2E7D1F)];
const _dayNames = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];
const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

final _kes = NumberFormat('#,###');

String _when(CoachingSession s) {
  final days = s.daysOfWeek.where((d) => d >= 1 && d <= 7).toList()..sort();
  final time = s.startTime.length >= 5 ? s.startTime.substring(0, 5) : s.startTime;
  final short = [for (final d in days) _dayShort[d - 1]];
  final dayText = switch (days.length) {
    0 => '',
    1 => _dayNames[days.first - 1],
    _ => '${short.sublist(0, short.length - 1).join(', ')} and ${short.last}',
  };
  return [if (dayText.isNotEmpty) dayText, time].join(' at ');
}

String? _sentence(String? text) {
  final t = (text ?? '').trim();
  if (t.isEmpty) return null;
  return RegExp(r'[.!?]$').hasMatch(t) ? t : '$t.';
}

/// Join a coach's session: when and where it runs, who's in, how to pay,
/// then one button to take a place.
class SessionBookingScreen extends ConsumerStatefulWidget {
  final String coachId;
  final String sessionId;

  const SessionBookingScreen({super.key, required this.coachId, required this.sessionId});

  @override
  ConsumerState<SessionBookingScreen> createState() => _SessionBookingScreenState();
}

class _SessionBookingScreenState extends ConsumerState<SessionBookingScreen> {
  bool _busy = false;

  Future<void> _join(CoachingSession s, String coachFirst) async {
    final roster = ref.read(detailedSessionEnrollmentsProvider(widget.sessionId)).valueOrNull ?? const [];
    if (roster.length >= s.maxPlayers) {
      TopNotification.showError(context, 'This session just filled up');
      return;
    }
    setState(() => _busy = true);
    try {
      if (AppConfig.demoMode && widget.sessionId.startsWith('demo-')) {
        // Demo: keep the booking on the phone.
        final joined = ref.read(demoJoinedSessionsProvider);
        ref.read(demoJoinedSessionsProvider.notifier).state = {...joined, widget.sessionId};
      } else {
        await ref.read(coachingServiceProvider).enrollInSession(widget.sessionId);
        ref.invalidate(detailedSessionEnrollmentsProvider(widget.sessionId));
        ref.invalidate(playerCoachingSummaryProvider);
        ref.invalidate(playerEnrollmentsProvider);
        ref.invalidate(providerSessionsProvider(widget.coachId));
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _busy = false);
      _joinedSheet(s, coachFirst);
    } catch (e) {
      debugPrint('Join session: $e');
      if (!mounted) return;
      setState(() => _busy = false);
      TopNotification.showError(context, 'Couldn’t book your place. Check your connection and try again.');
    }
  }

  void _joinedSheet(CoachingSession s, String coachFirst) {
    final next = nextOccurrence(s);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'You’re in',
        subtitle: s.name,
        footer: FoPill(label: 'Done', background: Fo.green, foreground: Fo.onAccent, onTap: () => Navigator.pop(ctx)),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (next != null) ...[
                  Text(
                    'First up',
                    style: Fo.t(13, weight: FontWeight.w600, color: _coachText, height: 18 / 13),
                  ),
                  Text(
                    DateFormat('EEEE d MMMM · HH:mm').format(next),
                    style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  '$coachFirst has your booking. ${s.paymentMethods.isEmpty ? 'Ask $coachFirst how to pay.' : 'Pay using the details on this page; $coachFirst marks it paid when it arrives.'}',
                  style: Fo.t(15, color: Fo.sec, height: 20 / 15),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(providerSessionsProvider(widget.coachId));
    final direct = ref.watch(specificCoachingSessionProvider(widget.sessionId));
    final s = sessions.valueOrNull?.where((x) => x.id == widget.sessionId).firstOrNull ?? direct.valueOrNull;
    final coach = ref.watch(specificProviderProvider(widget.coachId)).valueOrNull;
    final roster = ref.watch(detailedSessionEnrollmentsProvider(widget.sessionId)).valueOrNull;
    final mine = ref.watch(playerEnrollmentsProvider).valueOrNull ?? const [];
    final booked = mine.any((e) => e['session_id'] == widget.sessionId);
    final coachName = coach?.name ?? 'your coach';
    final coachFirst = coach?.name.split(' ').first ?? 'Your coach';

    if (s == null) {
      final loading = sessions.isLoading || direct.isLoading;
      return FoPage(
        children: [
          if (loading)
            const Padding(
              padding: EdgeInsets.only(top: 120),
              child: Center(child: CupertinoActivityIndicator()),
            )
          else ...[
            const SizedBox(height: 60),
            Icon(LucideIcons.calendarX, size: 32, color: Fo.sec),
            const SizedBox(height: 12),
            Text(
              'This session isn’t open any more',
              textAlign: TextAlign.center,
              style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22),
            ),
            const SizedBox(height: 4),
            Text(
              '$coachFirst may have closed it or changed the dates.',
              textAlign: TextAlign.center,
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ],
        ],
      );
    }

    final count = roster?.length ?? s.enrollmentCount;
    final left = (s.maxPlayers - count).clamp(0, 999);
    final full = left == 0 || s.status == 'full';
    final next = nextOccurrence(s);
    final where = [s.locationArea, s.location].map((x) => x.trim()).where((x) => x.isNotEmpty && x != 'Unknown Location').join(', ');
    final terms = switch (s.paymentTerms) {
      'upfront' => 'Pay when you book',
      'post' => 'Pay after the session',
      'per_session' => 'Pay each session',
      _ => 'Half now, half at the end',
    };

    return FoPage(
      bottom: _BottomBar(
        price: 'KES ${_kes.format(s.pricePerSession)}',
        terms: terms,
        label: booked
            ? 'You’re in'
            : full
            ? 'Full'
            : _busy
            ? 'Booking…'
            : 'Join',
        onTap: booked || full || _busy ? null : () => _join(s, coachFirst),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${s.sessionType == '1-on-1' ? 'Private lesson' : s.sessionType} · with $coachName',
                style: Fo.t(15, weight: FontWeight.w600, color: _coachText, height: 20 / 15),
              ),
              const SizedBox(height: 2),
              Semantics(
                header: true,
                child: Text(
                  s.name,
                  style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        // When it starts, on the coach colour.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(begin: Alignment(-.6, -1), end: Alignment(.6, 1), colors: [_coachTop, _coachBottom]),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                booked
                    ? 'You’re booked in'
                    : next == null
                    ? 'No dates left'
                    : 'Next session',
                style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .9), height: 18 / 13),
              ),
              const SizedBox(height: 1),
              Text(
                next == null ? 'Ask $coachFirst' : DateFormat('EEE d MMM · HH:mm').format(next),
                style: Fo.t(28, weight: FontWeight.w700, color: Colors.white, height: 34 / 28, spacing: -0.3),
              ),
              const SizedBox(height: 2),
              Text(
                [_when(s), '${s.durationMinutes} min', if (s.weeks > 0) '${s.weeks} ${s.weeks == 1 ? 'week' : 'weeks'}'].join(' · '),
                style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Glance([
          ('Places', full ? 'Full' : '$left left', 'of ${s.maxPlayers}', full ? _warn : _coachText),
          ('Level', s.targetSkillLevel.isEmpty ? 'All' : s.targetSkillLevel, 'golfers', _orangeText),
        ]),
        const SizedBox(height: 28),
        const FoH2('Details'),
        FoRowsCard(
          inset: 58,
          children: [
            _Detail(LucideIcons.calendar, const Color(0xFFE5304F), 'When', _when(s)),
            _Detail(LucideIcons.calendarRange, const Color(0xFFEE7A00), 'Runs', '${DateFormat('d MMM').format(s.startDate)} to ${DateFormat('d MMM').format(s.endDate)}'),
            if (where.isNotEmpty) _Detail(LucideIcons.mapPin, const Color(0xFF2E9E3A), 'Where', where),
            if ((s.prerequisites ?? '').trim().isNotEmpty) _Detail(LucideIcons.backpack, const Color(0xFF4D4AC8), 'Bring', s.prerequisites!.trim()),
          ],
        ),
        if ((s.description ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 28),
          const FoH2('What you’ll work on'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Text(s.description!.trim(), style: Fo.t(17, height: 23 / 17)),
          ),
        ],
        const SizedBox(height: 28),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Who’s in',
                    style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2),
                  ),
                ),
              ),
              Text(
                '$count of ${s.maxPlayers}',
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              ),
            ],
          ),
        ),
        _WhosIn(roster: roster ?? const [], max: s.maxPlayers),
        const SizedBox(height: 28),
        const FoH2('How to pay'),
        _HowToPay(methods: s.paymentMethods, amount: 'KES ${_kes.format(s.pricePerSession)} a session', coachFirst: coachFirst),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            '$terms. ${_sentence(s.cancellationPolicy) ?? 'Give $coachFirst 24 hours’ notice to cancel.'}',
            style: Fo.t(13, color: Fo.sec, height: 18 / 13),
          ),
        ),
      ],
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.price, required this.terms, required this.label, required this.onTap});
  final String price;
  final String terms;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(20, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
    decoration: BoxDecoration(
      color: Ob.bg,
      border: Border(top: BorderSide(color: Fo.sep, width: .5)),
    ),
    child: Row(
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              price,
              style: Fo.t(22, weight: FontWeight.w700, height: 27 / 22).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Text(
              'a session',
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ],
        ),
        const SizedBox(width: 16),
        Expanded(
          child: FoPill(label: label, background: onTap == null ? Fo.fill : Fo.green, foreground: onTap == null ? Fo.sec : Fo.onAccent, onTap: onTap),
        ),
      ],
    ),
  );
}

class _Glance extends StatelessWidget {
  const _Glance(this.items);
  final List<(String, String, String, Color)> items;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (label, value, sub, color)) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              label: '$label: $value $sub',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: Fo.t(13, weight: FontWeight.w600, color: color, height: 18 / 13),
                  ),
                  SizedBox(
                    height: 34,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                  ),
                  Text(
                    sub,
                    style: Fo.t(12, color: Fo.sec, height: 16 / 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _Detail extends StatelessWidget {
  const _Detail(this.icon, this.color, this.label, this.value);
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$label: $value',
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                ),
                Text(value, style: Fo.t(17, height: 22 / 17)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _WhosIn extends StatelessWidget {
  const _WhosIn({required this.roster, required this.max});
  final List<Map<String, dynamic>> roster;
  final int max;

  @override
  Widget build(BuildContext context) {
    final fill = max == 0 ? 0.0 : (roster.length / max).clamp(0.0, 1.0);
    final left = (max - roster.length).clamp(0, 999);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: Fo.track)),
                  FractionallySizedBox(
                    widthFactor: fill,
                    heightFactor: 1,
                    child: const ColoredBox(color: _coachBottom),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (roster.isNotEmpty)
                SizedBox(
                  width: 36 + 28.0 * (roster.take(6).length - 1),
                  height: 36,
                  child: Stack(
                    children: [
                      for (final (i, e) in roster.take(6).indexed.toList().reversed)
                        Positioned(
                          left: 28.0 * i,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Ob.cardFill, width: 2),
                            ),
                            child: _Face(e['User'] as Map?),
                          ),
                        ),
                    ],
                  ),
                ),
              if (roster.isNotEmpty) const SizedBox(width: 10),
              Expanded(
                child: Text(
                  roster.isEmpty
                      ? 'Nobody yet. Be the first in.'
                      : left == 0
                      ? 'Full'
                      : '$left ${left == 1 ? 'place' : 'places'} left',
                  style: Fo.t(15, color: Fo.sec, height: 20 / 15),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face(this.user);
  final Map? user;

  @override
  Widget build(BuildContext context) {
    final name = (user?['name'] as String?)?.trim() ?? '';
    final url = user?['avatarUrl'] as String?;
    if (url != null && url.isNotEmpty) return ProfileImage(url: url, name: name, size: 32, isCircle: true);
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final ini = parts.isEmpty ? '?' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: _avatarColors[name.codeUnits.fold<int>(0, (a, c) => a + c) % _avatarColors.length], shape: BoxShape.circle),
      child: Text(
        ini,
        style: Fo.t(12, weight: FontWeight.w700, color: Colors.white),
      ),
    );
  }
}

/// The coach's M-Pesa or cash details, with copy buttons for the numbers.
class _HowToPay extends StatelessWidget {
  const _HowToPay({required this.methods, required this.amount, required this.coachFirst});
  final List<PaymentMethod> methods;
  final String amount;
  final String coachFirst;

  @override
  Widget build(BuildContext context) {
    if (methods.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Text(
          '$coachFirst hasn’t added payment details yet. Ask them how to pay.',
          style: Fo.t(15, color: Fo.sec, height: 20 / 15),
        ),
      );
    }
    void copy(String what, String value) {
      Clipboard.setData(ClipboardData(text: value));
      HapticFeedback.selectionClick();
      TopNotification.showSuccess(context, '$what copied');
    }

    Widget row(IconData icon, Color tile, String title, String sub, {(String, String)? copyThis}) => Semantics(
      label: '$title, $sub',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                    ),
                ],
              ),
            ),
            if (copyThis != null)
              FoPress(
                onTap: () => copy(copyThis.$1, copyThis.$2),
                label: 'Copy ${copyThis.$1.toLowerCase()}',
                child: SizedBox(width: 44, height: 44, child: Icon(LucideIcons.copy, size: 18, color: Fo.green)),
              ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FoRowsCard(
          inset: 58,
          children: [
            for (final m in methods)
              if (m.type == 'cash')
                row(LucideIcons.banknote, const Color(0xFFB7791F), 'Cash', 'Pay $coachFirst in person')
              else ...[
                row(
                  LucideIcons.smartphone,
                  const Color(0xFF2E9E3A),
                  m.type == 'paybill'
                      ? 'Paybill ${m.number}'
                      : m.type == 'till'
                      ? 'Till ${m.number}'
                      : m.number,
                  [m.label, if (m.name.isNotEmpty) m.name].join(' · '),
                  copyThis: (
                    m.type == 'send_money'
                        ? 'Number'
                        : m.type == 'till'
                        ? 'Till number'
                        : 'Business number',
                    m.number,
                  ),
                ),
                if (m.type == 'paybill') row(LucideIcons.hash, const Color(0xFF8E8E93), 'Account ${m.account}', 'Paybill account number', copyThis: ('Account number', m.account)),
              ],
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'Pay $amount. $coachFirst marks it paid once the money arrives.',
            style: Fo.t(13, color: Fo.sec, height: 18 / 13),
          ),
        ),
      ],
    );
  }
}
