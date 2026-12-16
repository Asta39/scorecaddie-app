import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';
import 'coach_drill_builder_screen.dart';
import 'coach_drill_share.dart';
import 'coach_kit.dart';
import 'coach_students_screen.dart' show coachBookingsProvider, groupStudents;

enum _View { mine, sent }

/// Coach · Drills, as on the design canvas: the drill sent most on a card,
/// drills by area, your drills, and what you've sent lately.
class CoachDrillsScreen extends ConsumerStatefulWidget {
  const CoachDrillsScreen({super.key});

  @override
  ConsumerState<CoachDrillsScreen> createState() => _CoachDrillsScreenState();
}

class _CoachDrillsScreenState extends ConsumerState<CoachDrillsScreen> {
  _View _view = _View.mine;
  String? _area;

  static String _area0(Map<String, dynamic> d) {
    final c = '${d['category'] ?? ''}'.trim();
    return c == 'Short Game' ? 'Short game' : c;
  }

  void _open(Map<String, dynamic> d) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CoachDrillBuilderScreen(drill: d)));

  @override
  Widget build(BuildContext context) {
    final templatesAsync = ref.watch(coachDrillTemplatesProvider);
    final sentAsync = ref.watch(coachAssignmentsProvider);
    final drills = templatesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final sent = sentAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    String drillId(Map<String, dynamic> a) => '${a['drill_id'] ?? (a['drill'] as Map?)?['id']}';
    final sentTo = <String, Set<String>>{};
    for (final a in sent) {
      sentTo.putIfAbsent(drillId(a), () => {}).add('${a['player_id']}');
    }
    final top = drills.isEmpty
        ? null
        : (drills.where((d) => (sentTo['${d['id']}']?.length ?? 0) > 0).toList()
              ..sort((a, b) => (sentTo['${b['id']}']?.length ?? 0).compareTo(sentTo['${a['id']}']?.length ?? 0)))
            .firstOrNull;

    final areas = <String, int>{};
    for (final d in drills) {
      final a = _area0(d);
      if (a.isNotEmpty) areas[a] = (areas[a] ?? 0) + 1;
    }
    final mine = [
      for (final d in drills)
        if (_area == null || _area0(d) == _area) d,
    ]..sort((a, b) => '${b['created_at'] ?? ''}'.compareTo('${a['created_at'] ?? ''}'));
    final async = _view == _View.mine ? templatesAsync : sentAsync;
    final empty = (_view == _View.mine ? drills : sent).isEmpty;

    return CoachTabPage(
      onRefresh: () async {
        ref.invalidate(coachDrillTemplatesProvider);
        ref.invalidate(coachAssignmentsProvider);
      },
      children: [
        CoachTitle(
          'Drills',
          line: '${drills.length} ${drills.length == 1 ? 'drill' : 'drills'} · ${sent.length} sent to players',
          actions: [FoRoundButton(LucideIcons.plus, 'New drill', () => context.push('/coach/drills/new'))],
        ),
        const SizedBox(height: 16),
        CoachTabs<_View>(
          options: [(_View.mine, 'My drills · ${drills.length}'), (_View.sent, 'Sent · ${sent.length}')],
          selected: _view,
          onChanged: (v) => setState(() => _view = v),
        ),
        const SizedBox(height: 24),
        if (async.isLoading && empty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (async.hasError && empty)
          const CoachEmpty('Couldn’t load these', body: 'Pull down to try again.')
        else if (_view == _View.mine) ...[
          if (drills.isEmpty)
            CoachEmpty('No drills yet', body: 'Build a drill once and send it to any student.', action: 'New drill', onAction: () => context.push('/coach/drills/new'))
          else ...[
            if (top != null) ...[_topCard(top, sentTo['${top['id']}'] ?? const {}, sent.where((a) => drillId(a) == '${top['id']}').toList()), const SizedBox(height: 16)],
            if (areas.length > 1) ...[_areaChips(areas), const SizedBox(height: 24)] else const SizedBox(height: 8),
            CoachHeading(_area ?? 'My drills', note: 'Newest first'),
            const SizedBox(height: 10),
            FoList([
              for (final d in mine)
                FoRow(
                  '${d['name']}',
                  tone: drillTone(_area0(d)),
                  icon: drillIcon(_area0(d)),
                  subtitle: [_area0(d), d['difficulty']].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                  value: (sentTo['${d['id']}']?.length ?? 0) > 0 ? 'Sent ${sentTo['${d['id']}']!.length}' : 'Not sent',
                  onTap: () => _open(d),
                ),
            ]),
            if (sent.isNotEmpty) ...[
              const SizedBox(height: 28),
              CoachHeading('Recently sent', link: sent.length > 3 ? 'See all ${sent.length}' : null, onLink: () => setState(() => _view = _View.sent)),
              const SizedBox(height: 10),
              _sentList(sent.take(3).toList()),
            ],
          ],
        ] else if (sent.isEmpty)
          const CoachEmpty('Nothing sent yet', body: 'Send a drill from a student’s page, or from one of your drills.')
        else
          _sentList(sent),
      ],
    );
  }

  Widget _topCard(Map<String, dynamic> d, Set<String> players, List<Map<String, dynamic>> sends) {
    final tone = drillTone(_area0(d));
    final people = <String, (String, String?)>{};
    for (final a in sends) {
      final p = a['player'] as Map?;
      people['${a['player_id']}'] = ('${p?['name'] ?? 'Golfer'}', p?['avatarUrl'] as String?);
    }
    final mins = (d['duration_minutes'] as num?)?.toInt();
    return FoGradCard(
      tone: tone,
      label: 'Most sent drill, ${d['name']}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(12)),
            child: Icon(drillIcon(_area0(d)), size: 22, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Most sent', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15)),
              Text('${d['name']}', style: Fo.t(24, weight: FontWeight.w700, color: Colors.white, height: 30 / 24, spacing: -.2)),
              Text(
                [_area0(d), d['difficulty'], if (mins != null) '$mins min'].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: 'Share ${d['name']}',
            excludeSemantics: true,
            child: FoPress(
              onTap: () => _shareDrill(d),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), shape: BoxShape.circle),
                child: const Icon(LucideIcons.share, size: 18, color: Colors.white),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          CoachAvatarStack(people.values.toList()),
          const SizedBox(width: 10),
          Expanded(child: Text('Sent to ${players.length} ${players.length == 1 ? 'player' : 'players'}', style: Fo.t(15, color: Colors.white.withValues(alpha: .92)))),
        ]),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: tone,
          primary: 'Send to a student',
          onPrimary: () => _send(d),
          secondary: 'Edit',
          onSecondary: () => _open(d),
        ),
      ]),
    );
  }

  Widget _areaChips(Map<String, int> areas) {
    final entries = areas.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(children: [
        for (final (i, e) in entries.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Semantics(
            button: true,
            selected: _area == e.key,
            label: '${e.key}, ${e.value} ${e.value == 1 ? 'drill' : 'drills'}',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _area = _area == e.key ? null : e.key);
              },
              child: Container(
                height: 36,
                padding: const EdgeInsets.fromLTRB(5, 0, 14, 0),
                decoration: BoxDecoration(color: _area == e.key ? Ob.cream : Ob.cardFill, borderRadius: BorderRadius.circular(18)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: drillTone(e.key).gradient),
                    child: Text('${e.value}', style: Fo.t(13, weight: FontWeight.w700, color: Colors.white)),
                  ),
                  const SizedBox(width: 8),
                  Text(e.key, style: Fo.t(15, weight: FontWeight.w600, color: _area == e.key ? Ob.bg : null)),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _sentList(List<Map<String, dynamic>> list) {
    return CoachRows([
      for (var i = 0; i < list.length; i++) _sentRow(list[i], last: i == list.length - 1),
    ]);
  }

  Widget _sentRow(Map<String, dynamic> a, {required bool last}) {
    final p = a['player'] as Map?;
    final name = '${p?['name'] ?? 'Golfer'}';
    final when = DateTime.tryParse('${a['assigned_at']}')?.toLocal();
    final days = when == null ? null : DateTime.now().difference(when).inDays;
    final ago = when == null ? '' : (days! < 7 ? 'sent ${DateFormat('EEE').format(when)}' : 'sent ${DateFormat('d MMM').format(when)}');
    return CoachPersonRow(
      leading: CoachAvatar(name, url: p?['avatarUrl'] as String?),
      name: '${(a['drill'] as Map?)?['name'] ?? 'Drill'}',
      subtitle: [name, if (ago.isNotEmpty) ago].join(' · '),
      trailing: a['status'] == 'completed' ? CoachBadge('Done', color: Fo.green) : null,
      onTap: () => context.push('/coach/student/${a['player_id']}'),
      last: last,
    );
  }

  void _shareDrill(Map<String, dynamic> d) => shareDrill(
        context,
        ref,
        drillId: '${d['id']}',
        name: '${d['name']}',
        about: '${d['description'] ?? ''}',
        area: _area0(d),
        level: '${d['difficulty'] ?? ''}',
        minutes: (d['duration_minutes'] as num?)?.toInt(),
      );

  /// Picks a student to send [drill] to.
  void _send(Map<String, dynamic> drill) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SendSheet(drill: drill),
    );
  }
}

class _SendSheet extends ConsumerStatefulWidget {
  const _SendSheet({required this.drill});
  final Map<String, dynamic> drill;

  @override
  ConsumerState<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends ConsumerState<_SendSheet> {
  String? _busy;

  Future<void> _sendTo(String id, String name) async {
    setState(() => _busy = id);
    try {
      await ref.read(coachingServiceProvider).assignDrillToPlayer(drillId: widget.drill['id'], playerId: id);
      ref.invalidate(coachAssignmentsProvider);
      if (!mounted) return;
      Navigator.pop(context);
      TopNotification.showSuccess(context, '${widget.drill['name']} sent to ${name.split(' ').first}');
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn’t send the drill: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coachBookingsProvider);
    final students = groupStudents(async.valueOrNull ?? const [])..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final has = {
      for (final a in ref.watch(coachAssignmentsProvider).valueOrNull ?? const <Map<String, dynamic>>[])
        if ('${a['drill_id'] ?? (a['drill'] as Map?)?['id']}' == '${widget.drill['id']}') '${a['player_id']}',
    };
    return FoSheet(
      title: 'Send to a student',
      subtitle: '${widget.drill['name']}',
      children: [
        if (async.isLoading && students.isEmpty)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: CupertinoActivityIndicator()))
        else if (students.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text('Students show up here once they book one of your sessions.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: ColoredBox(
              color: Fo.sheetCard,
              child: Column(children: [
                for (var i = 0; i < students.length; i++)
                  CoachPersonRow(
                    name: students[i].name,
                    url: students[i].avatar,
                    subtitle: {for (final b in students[i].bookings) b.sessionName}.join(' · '),
                    trailing: _busy == students[i].id
                        ? const CupertinoActivityIndicator()
                        : Text(has.contains(students[i].id) ? 'Send again' : 'Send', style: Fo.t(17, weight: FontWeight.w600, color: has.contains(students[i].id) ? Fo.sec : Fo.green)),
                    onTap: _busy == null ? () => _sendTo(students[i].id, students[i].name) : null,
                    chevron: false,
                    last: i == students.length - 1,
                  ),
              ]),
            ),
          ),
      ],
    );
  }
}
