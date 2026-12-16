import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../core/utils/url_helper.dart';
import '../../providers/app_providers.dart';
import '../../widgets/coaching_notes.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../auth/setup_kit.dart';
import '../social/player_profile_screen.dart' show publicProfileProvider, publicProfileStatsProvider;
import 'coach_kit.dart';

enum _Show { all, owing, paid }

/// One booking of one of the coach's sessions, with what's still owed on it.
class CoachBooking {
  CoachBooking(this.raw, this.session);
  final Map<String, dynamic> raw;
  final CoachingSession? session;

  String get id => '${raw['id']}';
  String get playerId => '${raw['player_id'] ?? (raw['profile'] as Map?)?['id'] ?? ''}';
  String get name => '${(raw['profile'] as Map?)?['name'] ?? 'Golfer'}';
  String? get avatar => (raw['profile'] as Map?)?['avatarUrl'] as String?;
  String get sessionName => session?.name ?? '${(raw['coaching_sessions'] as Map?)?['name'] ?? 'Session'}';
  double get paid => (raw['amount_paid'] as num?)?.toDouble() ?? 0;
  double get price => session?.pricePerSession ?? 0;
  bool get paidUp => raw['payment_status'] == 'fully_paid';
  double get owed => paidUp ? 0 : (price - paid).clamp(0, double.infinity).toDouble();
  DateTime? get bookedAt => DateTime.tryParse('${raw['enrolled_at']}');
  bool get cancelled => raw['status'] == 'cancelled';
}

/// A player across however many of the coach's sessions they've booked.
class CoachStudent {
  CoachStudent(this.id, this.name, this.avatar);
  final String id;
  final String name;
  final String? avatar;
  final bookings = <CoachBooking>[];
  double get owed => bookings.fold(0, (a, b) => a + b.owed);
  bool get owes => owed > 0;
  DateTime? get since => bookings.map((b) => b.bookedAt).whereType<DateTime>().fold<DateTime?>(null, (a, d) => a == null || d.isBefore(a) ? d : a);

  /// The oldest booking still owing.
  DateTime? get owingSince => bookings.where((b) => b.owed > 0).map((b) => b.bookedAt).whereType<DateTime>().fold<DateTime?>(null, (a, d) => a == null || d.isBefore(a) ? d : a);
}

/// Every booking of the coach's sessions, with its session.
final coachBookingsProvider = Provider<AsyncValue<List<CoachBooking>>>((ref) {
  final enrollments = ref.watch(coachStudentsProvider);
  final sessions = ref.watch(coachSessionsProvider).valueOrNull ?? const <CoachingSession>[];
  final byId = {for (final s in sessions) s.id: s};
  return enrollments.whenData((list) => [
        for (final e in list)
          if (e['status'] != 'cancelled') CoachBooking(e, byId['${e['session_id']}']),
      ]);
});

List<CoachStudent> groupStudents(List<CoachBooking> bookings) {
  final byId = <String, CoachStudent>{};
  for (final b in bookings) {
    if (b.playerId.isEmpty) continue;
    byId.putIfAbsent(b.playerId, () => CoachStudent(b.playerId, b.name, b.avatar)).bookings.add(b);
  }
  return byId.values.toList();
}

/// Coach · Students, as on the design canvas: search, who owes on an orange
/// card, then everyone, those who owe first.
class CoachStudentsScreen extends ConsumerStatefulWidget {
  const CoachStudentsScreen({super.key});

  @override
  ConsumerState<CoachStudentsScreen> createState() => _CoachStudentsScreenState();
}

class _CoachStudentsScreenState extends ConsumerState<CoachStudentsScreen> {
  final _query = TextEditingController();
  _Show _show = _Show.all;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coachBookingsProvider);
    final all = groupStudents(async.valueOrNull ?? const [])
      ..sort((a, b) {
        final o = b.owed.compareTo(a.owed);
        return o != 0 ? o : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final owing = all.where((s) => s.owes).toList();
    final q = _query.text.trim().toLowerCase();
    final shown = all.where((s) {
      if (q.isNotEmpty && !s.name.toLowerCase().contains(q) && !s.bookings.any((b) => b.sessionName.toLowerCase().contains(q))) return false;
      return switch (_show) { _Show.all => true, _Show.owing => s.owes, _Show.paid => !s.owes };
    }).toList();

    return CoachTabPage(
      onRefresh: () async {
        ref.invalidate(coachStudentsProvider);
        ref.invalidate(coachSessionsProvider);
      },
      children: [
        CoachTitle(
          'Students',
          line: all.isEmpty ? null : '${all.length} ${all.length == 1 ? 'student' : 'students'} · ${owing.isEmpty ? 'everyone’s paid up' : '${owing.length} still owe'}',
        ),
        const SizedBox(height: 16),
        SetupField(
          controller: _query,
          hint: 'Name or session',
          onChanged: (_) => setState(() {}),
          suffix: Padding(padding: const EdgeInsets.only(right: 10), child: Icon(LucideIcons.search, size: 18, color: Fo.sec)),
        ),
        const SizedBox(height: 12),
        CoachTabs<_Show>(
          options: [
            (_Show.all, 'All · ${all.length}'),
            (_Show.owing, 'Owes · ${owing.length}'),
            (_Show.paid, 'Paid up · ${all.length - owing.length}'),
          ],
          selected: _show,
          onChanged: (v) => setState(() => _show = v),
        ),
        const SizedBox(height: 24),
        if (owing.isNotEmpty && _show != _Show.paid && q.isEmpty) ...[
          _owedCard(owing),
          const SizedBox(height: 24),
        ],
        CoachHeading('Your students', note: shown.isEmpty ? null : (_show == _Show.all ? 'By who owes' : '${shown.length}')),
        const SizedBox(height: 10),
        if (async.isLoading && all.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (async.hasError && all.isEmpty)
          const CoachEmpty('Couldn’t load your students', body: 'Pull down to try again.')
        else if (all.isEmpty)
          const CoachEmpty('No students yet', body: 'Players who book your sessions show up here.')
        else if (shown.isEmpty)
          const CoachEmpty('Nobody matches that')
        else
          CoachRows([
            for (var i = 0; i < shown.length; i++) _row(shown[i], last: i == shown.length - 1),
          ]),
      ],
    );
  }

  Widget _owedCard(List<CoachStudent> owing) {
    final total = owing.fold<double>(0, (a, s) => a + s.owed);
    final oldest = owing.map((s) => s.owingSince).whereType<DateTime>().fold<DateTime?>(null, (a, d) => a == null || d.isBefore(a) ? d : a);
    final days = oldest == null ? null : DateTime.now().difference(oldest).inDays;
    return FoGradCard(
      tone: FoTone.orange,
      label: 'Still owed ${kes(total)} by ${owing.length} ${owing.length == 1 ? 'student' : 'students'}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Still owed', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15)),
        const SizedBox(height: 2),
        Text(kes(total), style: Fo.t(40, weight: FontWeight.w700, color: Colors.white, height: 46 / 40, spacing: -1)),
        const SizedBox(height: 12),
        Row(children: [
          CoachAvatarStack([for (final s in owing) (s.name, s.avatar)]),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              days == null ? '${owing.length} ${owing.length == 1 ? 'student' : 'students'}' : 'Oldest ${days == 0 ? 'today' : '$days ${days == 1 ? 'day' : 'days'}'}',
              style: Fo.t(15, color: Colors.white.withValues(alpha: .92)),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: FoTone.orange,
          primary: 'Record a payment',
          onPrimary: () => context.push('/coach/payments/record'),
          secondary: 'Open Money',
          onSecondary: () => context.go('/coach/payments'),
        ),
      ]),
    );
  }

  Widget _row(CoachStudent s, {required bool last}) {
    final sessions = {for (final b in s.bookings) b.sessionName}.toList();
    return CoachPersonRow(
      name: s.name,
      url: s.avatar,
      subtitle: sessions.isEmpty ? 'Coaching' : sessions.join(' · '),
      trailing: s.owes
          ? Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(kes(s.owed), style: Fo.t(15, weight: FontWeight.w600, color: Fo.orange)),
              Text('Owes', style: Fo.t(12, color: Fo.sec)),
            ])
          : CoachBadge('Paid up', color: Fo.green),
      onTap: () => context.push('/coach/student/${s.id}'),
      last: last,
    );
  }
}

/// Coach · Student, as on the design canvas: what they owe, the three things
/// a coach does (send a drill, call, message), their game, their sessions,
/// the drills sent and the notes you share.
class CoachStudentScreen extends ConsumerWidget {
  const CoachStudentScreen({super.key, required this.playerId});
  final String playerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings = ref.watch(coachBookingsProvider);
    final student = groupStudents(bookings.valueOrNull ?? const []).where((s) => s.id == playerId).firstOrNull;
    final profile = ref.watch(publicProfileProvider(playerId)).valueOrNull;
    final stats = ref.watch(publicProfileStatsProvider(playerId)).valueOrNull;
    final assignments = (ref.watch(coachAssignmentsProvider).valueOrNull ?? const <Map<String, dynamic>>[]).where((a) => '${a['player_id']}' == playerId).toList();
    final name = student?.name ?? '${profile?['name'] ?? (bookings.isLoading ? '' : 'Student')}';
    final phone = '${profile?['phone'] ?? ''}'.trim();
    final hcp = (profile?['handicapIndex'] as num?)?.toDouble();
    final since = student?.since;

    return FoPage(
      onBack: () => context.pop(),
      onRefresh: () async {
        ref.invalidate(coachStudentsProvider);
        ref.invalidate(coachAssignmentsProvider);
      },
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text(name, style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -.4))),
            if (since != null) Text('Your student since ${DateFormat(since.year == DateTime.now().year ? 'MMMM' : 'MMMM y').format(since)}', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 20),
        if (bookings.isLoading && student == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else ...[
          _money(context, student, name),
          const SizedBox(height: 12),
          _actions(context, name, phone),
          const SizedBox(height: 28),
          CoachHeading('Game', tone: FoTone.green, icon: LucideIcons.flag),
          const SizedBox(height: 10),
          FoStats([
            FoStat('Handicap', hcp?.toStringAsFixed(1) ?? '—', hcp == null ? 'Not set' : 'Index', Fo.green),
            FoStat('Average', _num(stats?['avgScore']), '${stats?['totalRounds'] ?? 0} rounds', Fo.blue),
            FoStat('Best', _num(stats?['bestScore']), 'Lowest round', Fo.orange),
          ]),
          const SizedBox(height: 28),
          if (student != null && student.bookings.isNotEmpty) ...[
            CoachHeading('With you', tone: FoTone.blue, icon: LucideIcons.calendar),
            const SizedBox(height: 10),
            FoList([
              for (final b in student.bookings)
                FoRow(
                  b.sessionName,
                  tone: b.session == null ? FoTone.grey : sessionTone(b.session!),
                  icon: b.session == null ? LucideIcons.users : sessionIcon(b.session!),
                  subtitle: [
                    if (b.bookedAt != null) 'Booked ${DateFormat('d MMM').format(b.bookedAt!)}',
                    if (b.session != null) sessionProgress(b.session!),
                  ].join(' · '),
                  value: b.paidUp ? 'Paid' : '${coachKes.format(b.paid)} of ${coachKes.format(b.price)}',
                  onTap: b.session == null ? null : () => context.push('/coach/session/${b.session!.id}'),
                ),
            ]),
            const SizedBox(height: 28),
          ],
          CoachHeading('Drills sent', tone: FoTone.orange, icon: LucideIcons.target, link: 'Send', onLink: () => showAssignDrill(context, playerId, name)),
          const SizedBox(height: 10),
          if (assignments.isEmpty)
            CoachEmpty('No drills sent yet', body: 'Send ${name.split(' ').first} a drill to practise between sessions.')
          else
            FoList([
              for (final a in assignments)
                FoRow(
                  '${(a['drill'] as Map?)?['name'] ?? 'Drill'}',
                  tone: FoTone.orange,
                  icon: LucideIcons.target,
                  subtitle: [
                    if (DateTime.tryParse('${a['assigned_at']}') case final d?) 'Sent ${DateFormat('d MMM').format(d)}',
                    if ((a['drill'] as Map?)?['category'] case final c? when '$c'.isNotEmpty) '$c',
                  ].join(' · '),
                  value: a['status'] == 'completed' ? 'Done' : null,
                ),
            ]),
          const SizedBox(height: 28),
          CoachingNotes(coachId: ref.watch(authStateProvider).valueOrNull?.id ?? '', playerId: playerId, otherName: name.split(' ').first),
        ],
      ],
    );
  }

  static String _num(Object? v) {
    if (v is num) return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    return '—';
  }

  Widget _money(BuildContext context, CoachStudent? s, String name) {
    if (s == null || !s.owes) {
      return CoachCard(
        child: Row(children: [
          CoachAvatar(name, url: s?.avatar, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Paid up', style: Fo.t(22, weight: FontWeight.w700, color: Fo.green, height: 28 / 22)),
              Text(s == null ? 'No bookings with you right now' : 'Nothing owed on ${s.bookings.length == 1 ? 'their session' : 'their sessions'}', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
        ]),
      );
    }
    final owing = s.bookings.where((b) => b.owed > 0).toList();
    final first = owing.first;
    return FoGradCard(
      tone: FoTone.orange,
      label: '${name.split(' ').first} owes ${kes(s.owed)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CoachAvatar(name, url: s.avatar, size: 52, ring: const Color(0xE6FFFFFF)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Owes you', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15)),
              Text(kes(s.owed), style: Fo.t(30, weight: FontWeight.w700, color: Colors.white, height: 36 / 30, spacing: -.5)),
              Text(
                [owing.length == 1 ? first.sessionName : '${owing.length} sessions', if (s.owingSince != null) 'since ${DateFormat('d MMM').format(s.owingSince!)}'].join(' · '),
                style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: FoTone.orange,
          primary: 'Record payment',
          onPrimary: () => context.push('/coach/payments/record?enrollment=${first.id}'),
        ),
      ]),
    );
  }

  Widget _actions(BuildContext context, String name, String phone) {
    Widget tile(FoTone tone, IconData icon, String label, VoidCallback? onTap) => Expanded(
          child: Opacity(
            opacity: onTap == null ? .45 : 1,
            child: CoachCard(
              radius: 18,
              padding: const EdgeInsets.symmetric(vertical: 14),
              onTap: onTap,
              label: label,
              child: Column(children: [
                FoTile(tone, icon, size: 34, radius: 10, iconSize: 18),
                const SizedBox(height: 8),
                Text(label, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
              ]),
            ),
          ),
        );
    return Row(children: [
      tile(FoTone.orange, LucideIcons.target, 'Send drill', () => showAssignDrill(context, playerId, name)),
      const SizedBox(width: 10),
      tile(FoTone.green, LucideIcons.phone, 'Call', phone.isEmpty ? null : () => UrlHelper.launchCaller(phone)),
      const SizedBox(width: 10),
      tile(FoTone.blue, LucideIcons.messageCircle, 'WhatsApp', phone.isEmpty ? null : () => UrlHelper.launchWhatsApp(phone)),
    ]);
  }
}

/// Sends one of the coach's drills to a player.
void showAssignDrill(BuildContext context, String playerId, String playerName) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AssignDrillSheet(playerId: playerId, playerName: playerName),
    );

class _AssignDrillSheet extends ConsumerStatefulWidget {
  const _AssignDrillSheet({required this.playerId, required this.playerName});
  final String playerId;
  final String playerName;

  @override
  ConsumerState<_AssignDrillSheet> createState() => _AssignDrillSheetState();
}

class _AssignDrillSheetState extends ConsumerState<_AssignDrillSheet> {
  String? _busyId;

  Future<void> _assign(Map<String, dynamic> drill) async {
    setState(() => _busyId = drill['id'].toString());
    try {
      await ref.read(coachingServiceProvider).assignDrillToPlayer(drillId: drill['id'], playerId: widget.playerId);
      ref.invalidate(coachAssignmentsProvider);
      if (!mounted) return;
      Navigator.pop(context);
      TopNotification.showSuccess(context, '${drill['name']} sent to ${widget.playerName.split(' ').first}');
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn\'t send the drill: $e');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coachDrillTemplatesProvider);
    final drills = async.valueOrNull ?? const <Map<String, dynamic>>[];
    return FoSheet(
      title: 'Send a drill',
      subtitle: 'To ${widget.playerName}',
      children: [
        if (async.isLoading && drills.isEmpty)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: CupertinoActivityIndicator()))
        else
          FoList(color: Fo.sheetCard, [
            for (final d in drills)
              FoRow(
                '${d['name']}',
                tone: drillTone('${d['category'] ?? ''}'),
                icon: LucideIcons.target,
                subtitle: [d['category'], d['difficulty']].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                trailing: _busyId == d['id'].toString()
                    ? const CupertinoActivityIndicator()
                    : Text('Send', style: Fo.t(17, weight: FontWeight.w600, color: Fo.green)),
                onTap: _busyId == null ? () => _assign(d) : null,
              ),
            FoRow('Make a new drill', tone: FoTone.grey, icon: LucideIcons.plus, onTap: () {
              Navigator.pop(context);
              context.push('/coach/drills/new');
            }),
          ]),
      ],
    );
  }
}
