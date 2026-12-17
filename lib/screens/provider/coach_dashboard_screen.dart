import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../core/utils/rating_summary.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/notifications/notification_bell.dart';
import '../onboarding/ob_style.dart';
import '../profile/profile_screen.dart';
import 'coach_kit.dart';
import 'coach_session_share.dart';

/// The coach's colour: the star's gold.
const coachGold = Color(0xFFB7791F);

/// When a recurring session next runs, or null once it has finished.
DateTime? nextOccurrence(CoachingSession s, [DateTime? from]) {
  final asked = from ?? DateTime.now();
  final now = asked.isBefore(s.startDate) ? s.startDate : asked;
  final parts = s.startTime.split(':');
  final h = int.tryParse(parts.first) ?? 0;
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  final end = DateTime(s.endDate.year, s.endDate.month, s.endDate.day, 23, 59);
  for (var i = 0; i < 14; i++) {
    final d = DateTime(now.year, now.month, now.day + i, h, m);
    if (d.isBefore(now)) continue;
    if (d.isAfter(end)) return null;
    if (s.daysOfWeek.contains(d.weekday)) return d;
  }
  return null;
}

/// How many times a session runs in the 7 days from [from].
int runsThisWeek(CoachingSession s, [DateTime? from]) {
  final now = from ?? DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final end = DateTime(s.endDate.year, s.endDate.month, s.endDate.day);
  var n = 0;
  for (var i = 0; i < 7; i++) {
    final d = today.add(Duration(days: i));
    if (d.isBefore(DateTime(s.startDate.year, s.startDate.month, s.startDate.day)) || d.isAfter(end)) continue;
    if (s.daysOfWeek.contains(d.weekday)) n++;
  }
  return n;
}

/// How many students first booked with the coach after [since]. One student
/// with several bookings counts once, and only from their first booking.
int newStudentsSince(List<Map<String, dynamic>> enrollments, DateTime since) {
  final first = <String, DateTime>{};
  for (final e in enrollments) {
    final player = e['player_id'] as String?;
    final at = DateTime.tryParse(e['enrolled_at'] as String? ?? '');
    if (player == null || at == null) continue;
    final seen = first[player];
    if (seen == null || at.isBefore(seen)) first[player] = at;
  }
  return first.values.where((at) => at.isAfter(since)).length;
}

/// Coach · Today, as on the design canvas: the photo behind the title, the
/// next session on a teal card, bookings on or off, the week in figures,
/// money in and owed, shortcuts, and the newest students.
class CoachDashboardScreen extends ConsumerStatefulWidget {
  const CoachDashboardScreen({super.key});

  @override
  ConsumerState<CoachDashboardScreen> createState() => _CoachDashboardScreenState();
}

class _CoachDashboardScreenState extends ConsumerState<CoachDashboardScreen> {
  static const _banner = 'assets/images/coach-today-banner.webp';

  Future<void> _refresh() async {
    ref.invalidate(coachSessionsProvider);
    ref.invalidate(coachStudentsProvider);
    ref.invalidate(coachProfileStatsProvider);
    ref.invalidate(coachRevenueBreakdownProvider);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final stats = ref.watch(coachProfileStatsProvider).valueOrNull;
    final live = ref.watch(coachRealtimeProfileProvider).valueOrNull;
    final revenue = ref.watch(coachRevenueBreakdownProvider).valueOrNull;
    final sessions = ref.watch(coachSessionsProvider).valueOrNull ?? const <CoachingSession>[];
    final students = ref.watch(coachStudentsProvider).valueOrNull ?? const <Map<String, dynamic>>[];

    final now = DateTime.now();
    final hour = now.hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    final first = (profile?.name ?? 'Coach').trim().split(' ').first;
    final name = first.isEmpty ? 'Coach' : first[0].toUpperCase() + first.substring(1);

    final running = sessions.where((s) => s.status == 'active' || s.status == 'full').toList();
    final upcoming = [
      for (final s in running)
        if (nextOccurrence(s) case final at?) (s, at),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final available = (profile?.providerStatus ?? 'OFFLINE') == 'AVAILABLE';
    final reviews = profile?.uid == null ? null : ref.watch(providerReviewsProvider(profile!.uid!)).valueOrNull;
    // No reviews, no rating: the stored 5.0 is a placeholder until players rate them.
    final rating = ratingSummary(
      reviews ?? const [],
      storedRating: ((live?['rating'] ?? stats?['rating'] ?? 0) as num).toDouble(),
      storedCount: (live?['totalReviews'] as num?)?.toInt(),
    ).rating;
    final views = ((live?['views'] ?? stats?['views'] ?? 0) as num).toInt();
    final joined30 = newStudentsSince(students, now.subtract(const Duration(days: 30)));
    final studentCount = (stats?['students'] as num?)?.toInt() ?? {for (final e in students) e['player_id']}.length;
    final week = running.fold<int>(0, (a, s) => a + runsThisWeek(s, now));

    return FoPhotoPage(
      banner: _banner,
      gap: 108,
      onRefresh: _refresh,
      hero: _header(profile?.name ?? 'Coach', profile?.avatarUrl, '${DateFormat('EEE d MMM').format(now)} · $greeting, $name'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _nextUp(upcoming.firstOrNull, students),
            const SizedBox(height: 12),
            _bookings(available),
            const SizedBox(height: 12),
            FoStats([
              FoStat('Sessions', '$week', 'This week', Fo.green),
              FoStat('Students', '$studentCount', joined30 > 0 ? '+$joined30 in 30 days' : 'So far', Fo.blue),
              rating > 0 ? FoStat('Rating', rating.toStringAsFixed(1), views > 0 ? '$views views' : 'From players', Fo.orange) : FoStat('Views', '$views', 'Your profile', Fo.orange),
            ]),
            const SizedBox(height: 28),
            _money(revenue, students, sessions),
            const SizedBox(height: 12),
            _shortcuts(),
            const SizedBox(height: 28),
            _newStudents(students),
          ]),
        ),
      ],
    );
  }

  // ── header ────────────────────────────────────────────────────────────

  Widget _header(String fullName, String? avatar, String line) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FoPhotoTitle('Today', actions: [
        FoGlassCircle(child: NotificationBell(color: Ob.cream)),
        FoPress(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
          label: 'You: your profile and settings',
          child: Container(
            decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x1F000000), blurRadius: 10, offset: Offset(0, 2))]),
            child: CoachAvatar(fullName, url: avatar, size: 44),
          ),
        ),
      ]),
      const SizedBox(height: 2),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(line, style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15, shadows: Fo.photoShadow)),
      ),
    ]);
  }

  // ── next up ───────────────────────────────────────────────────────────

  Widget _nextUp((CoachingSession, DateTime)? next, List<Map<String, dynamic>> students) {
    if (next == null) {
      return CoachEmpty(
        'No sessions coming up',
        body: 'Create a session and players can book it.',
        action: 'New session',
        onAction: () => context.push('/create-session'),
      );
    }
    final (s, at) = next;
    final now = DateTime.now();
    final today = DateUtils.isSameDay(at, now);
    final tomorrow = DateUtils.isSameDay(at, now.add(const Duration(days: 1)));
    final day = today ? 'Today' : (tomorrow ? 'Tomorrow' : DateFormat('EEE d MMM').format(at));
    final wait = at.difference(now);
    final inText = wait.inMinutes < 60 ? 'In ${wait.inMinutes.clamp(1, 59)} min' : (wait.inHours < 24 ? 'In ${wait.inHours} h' : 'In ${(wait.inHours / 24).ceil()} days');
    final booked = students.where((e) => e['session_id'] == s.id && e['status'] != 'cancelled').toList();
    final owe = booked.where((e) => e['payment_status'] != 'fully_paid').length;
    final place = [sessionArea(s), if (s.location.isNotEmpty && s.location != sessionArea(s)) s.location].join(' · ');
    return FoGradCard(
      tone: FoTone.teal,
      label: 'Next session, ${s.name}, $day at ${DateFormat.Hm().format(at)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Next up · $day', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15)),
              Text(DateFormat.Hm().format(at), style: Fo.t(48, weight: FontWeight.w700, color: Colors.white, height: 54 / 48, spacing: -1.5)),
              Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 27 / 22, spacing: -.2)),
              if (place.isNotEmpty) Text(place, style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15)),
            ]),
          ),
          CoachGlassBadge(inText),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          if (booked.isNotEmpty) ...[
            CoachAvatarStack([for (final e in booked) (((e['profile'] as Map?)?['name'] as String?) ?? 'Golfer', (e['profile'] as Map?)?['avatarUrl'] as String?)]),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              '${s.enrollmentCount} of ${s.maxPlayers} booked${owe > 0 ? ' · $owe owe' : ''}',
              style: Fo.t(15, color: Colors.white.withValues(alpha: .92)),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: FoTone.teal,
          primary: 'Open session',
          onPrimary: () => context.push('/coach/session/${s.id}'),
          secondary: 'Share',
          onSecondary: () => shareSession(context, ref, s),
        ),
      ]),
    );
  }

  Widget _bookings(bool available) {
    return FoList([
      FoRow(
        'Taking bookings',
        tone: FoTone.green,
        icon: LucideIcons.calendarCheck,
        subtitle: available ? 'Players can book you now' : 'Hidden from new bookings',
        toggle: available,
        onTap: () => ref.read(supabaseServiceProvider).updateStatus(available ? 'OFFLINE' : 'AVAILABLE'),
      ),
    ]);
  }

  // ── money ─────────────────────────────────────────────────────────────

  Widget _money(Map<String, double>? revenue, List<Map<String, dynamic>> students, List<CoachingSession> sessions) {
    final mpesa = revenue?['MPESA'] ?? 0, cash = revenue?['CASH'] ?? 0, bank = revenue?['BANK'] ?? 0;
    final total = mpesa + cash + bank;
    final price = {for (final s in sessions) s.id: s.pricePerSession};
    final owing = [
      for (final e in students)
        if (e['payment_status'] != 'fully_paid' && e['status'] != 'cancelled')
          ((price[e['session_id']] ?? 0) - ((e['amount_paid'] as num?)?.toDouble() ?? 0)).clamp(0, double.infinity).toDouble(),
    ].where((v) => v > 0).toList();
    final owed = owing.fold<double>(0, (a, v) => a + v);
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(t, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CoachHeading('Money', link: 'Open', onLink: () => context.go('/coach/payments')),
      const SizedBox(height: 10),
      CoachCard(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text('Collected so far', style: Fo.t(15, color: Fo.sec, height: 20 / 15))),
            Text(kes(total), style: Fo.t(26, weight: FontWeight.w700, height: 32 / 26)),
          ]),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: total <= 0
                  ? ColoredBox(color: Fo.track)
                  : Row(children: [
                      if (mpesa > 0) Expanded(flex: (mpesa * 100 / total).round().clamp(1, 100), child: Container(decoration: BoxDecoration(gradient: FoTone.green.gradient))),
                      if (mpesa > 0 && cash + bank > 0) const SizedBox(width: 2),
                      if (cash > 0) Expanded(flex: (cash * 100 / total).round().clamp(1, 100), child: Container(decoration: BoxDecoration(gradient: FoTone.blue.gradient))),
                      if (cash > 0 && bank > 0) const SizedBox(width: 2),
                      if (bank > 0) Expanded(flex: (bank * 100 / total).round().clamp(1, 100), child: Container(decoration: BoxDecoration(gradient: FoTone.violet.gradient))),
                    ]),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 16, runSpacing: 4, children: [
            legend(Fo.green, 'M-Pesa ${coachKes.format(mpesa)}'),
            legend(Fo.blue, 'Cash ${coachKes.format(cash)}'),
            legend(Fo.violet, 'Bank ${coachKes.format(bank)}'),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Fo.sep))),
            child: Row(children: [
              Expanded(
                child: owing.isEmpty
                    ? Text('Nobody owes you', style: Fo.t(15, height: 20 / 15))
                    : Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '${owing.length} ${owing.length == 1 ? 'student owes' : 'students owe'} '),
                          TextSpan(text: kes(owed), style: Fo.t(15, weight: FontWeight.w700, color: Fo.orange)),
                        ]),
                        style: Fo.t(15, height: 20 / 15),
                      ),
              ),
              FoPress(
                onTap: () => context.push('/coach/payments/record'),
                label: 'Record a payment',
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: Ob.cream, borderRadius: BorderRadius.circular(16)),
                  child: Center(widthFactor: 1, child: Text('Record', style: Fo.t(15, weight: FontWeight.w600, color: Ob.bg))),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ]);
  }

  Widget _shortcuts() {
    Widget tile(FoTone tone, IconData icon, String title, String body, VoidCallback onTap) => Expanded(
          child: CoachCard(
            radius: 18,
            padding: const EdgeInsets.all(14),
            onTap: onTap,
            label: '$title, $body',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FoTile(tone, icon, size: 34, radius: 10, iconSize: 18),
              const SizedBox(height: 10),
              Text(title, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
              const SizedBox(height: 1),
              Text(body, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
        );
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tile(FoTone.blue, LucideIcons.calendarPlus, 'New session', 'Group, clinic or camp', () => context.push('/create-session')),
        const SizedBox(width: 10),
        tile(FoTone.orange, LucideIcons.target, 'New drill', 'Build once, send to anyone', () => context.push('/coach/drills/new')),
      ]),
    );
  }

  // ── new students ──────────────────────────────────────────────────────

  Widget _newStudents(List<Map<String, dynamic>> list) {
    final loading = ref.watch(coachStudentsProvider).isLoading && list.isEmpty;
    final latest = [...list]..sort((a, b) => (b['enrolled_at'] ?? '').toString().compareTo((a['enrolled_at'] ?? '').toString()));
    final shown = latest.take(3).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CoachHeading('New students', link: list.isEmpty ? null : 'See all', onLink: () => context.go('/coach/students')),
      const SizedBox(height: 10),
      if (loading)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CupertinoActivityIndicator()))
      else if (shown.isEmpty)
        const CoachEmpty('Nobody yet', body: 'Students show up here when they book a session.')
      else
        CoachRows([
          for (var i = 0; i < shown.length; i++) _studentRow(shown[i], last: i == shown.length - 1),
        ]),
    ]);
  }

  Widget _studentRow(Map<String, dynamic> e, {required bool last}) {
    final p = e['profile'] as Map?;
    final name = (p?['name'] as String?) ?? 'Golfer';
    final joined = DateTime.tryParse('${e['enrolled_at']}');
    final isNew = joined != null && DateTime.now().difference(joined).inDays < 7;
    final paid = e['payment_status'] == 'fully_paid';
    final session = (e['coaching_sessions'] as Map?)?['name'] ?? 'a session';
    return CoachPersonRow(
      name: name,
      url: p?['avatarUrl'] as String?,
      subtitle: ['Booked $session', if (joined != null) DateFormat('d MMM').format(joined)].join(' · '),
      trailing: !paid ? CoachBadge('Owes', color: Fo.orange) : (isNew ? CoachBadge('New', color: Fo.green) : null),
      onTap: () => context.push('/coach/student/${e['player_id']}'),
      last: last,
    );
  }
}
