import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/competition.dart';
import '../../../core/providers/club_feed_provider.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/competition_providers.dart';
import '../../../widgets/folio/fo_stat_card.dart';
import '../../../widgets/folio/folio.dart';
import '../../competitions/competition_detail_screen.dart' show CompetitionEntrySheet;
import '../../onboarding/ob_forms.dart' show showObSheet;
import '../../onboarding/ob_style.dart';
import 'feed_tab.dart' show ClubNote;

/// Competitions still to come (or on now).
const _pink = ObColor(Color(0xFFE5304F), Color(0xFFFF375F));

/// Competitions that have finished.
const _done = ObColor(Color(0xFF8E8E93), Color(0xFF636366));

bool _finished(Competition c) => c.status == 'completed' || c.status == 'closed' || c.status == 'cancelled';

/// "Stroke play", not "Stroke Play".
String _format(Competition c) {
  final l = c.formatLabel;
  return l.isEmpty ? l : l[0] + l.substring(1).toLowerCase();
}

/// Club → Events: the club's competitions on a month calendar, with what's
/// coming up, or as a list with results.
class ClubEventsTab extends ConsumerStatefulWidget {
  const ClubEventsTab({super.key});

  @override
  ConsumerState<ClubEventsTab> createState() => _ClubEventsTabState();
}

class _ClubEventsTabState extends ConsumerState<ClubEventsTab> {
  bool _calendar = true;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _day;

  @override
  Widget build(BuildContext context) {
    final club = ref.watch(activeClubProvider);
    final memberships = ref.watch(userClubMembershipsProvider);
    if (memberships.hasValue && club == null) {
      return const ClubNote(icon: LucideIcons.calendar, title: 'No club events yet', body: 'Join your club to see its competitions and enter them.');
    }
    if (club == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator.adaptive()));
    if (club.status == 'pending') {
      return const ClubNote(icon: LucideIcons.hourglass, title: 'Waiting for the club', body: 'You’ll see its events once the club confirms you.');
    }
    return ref.watch(competitionsForClubProvider(club.clubId)).when(
          loading: () => const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator.adaptive())),
          error: (_, _) => const ClubNote(icon: LucideIcons.wifiOff, title: 'Can’t load events', body: 'Check your connection and pull down to try again.'),
          data: (all) {
            final comps = all.where((c) => c.status != 'cancelled').toList()..sort((a, b) => a.startDate.compareTo(b.startDate));
            final upcoming = comps.where((c) => !_finished(c)).toList();
            final results = comps.where(_finished).toList().reversed.toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: SizedBox(
                    width: 220,
                    child: FoSegmented<bool>(
                      options: const [(false, 'List'), (true, 'Calendar')],
                      selected: _calendar,
                      onChanged: (v) => setState(() => _calendar = v),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (_calendar) ..._calendarView(comps, upcoming) else ..._listView(upcoming, results),
              ],
            );
          },
        );
  }

  List<Widget> _listView(List<Competition> upcoming, List<Competition> results) => [
        const FoH2('Coming up'),
        if (upcoming.isEmpty)
          const ClubNote(icon: LucideIcons.calendar, title: 'Nothing coming up', body: 'New competitions show up here as soon as the club adds them.')
        else
          _EventList(upcoming),
        if (results.isNotEmpty) ...[
          const SizedBox(height: 28),
          const FoH2('Results'),
          _EventList(results.take(12).toList()),
        ],
      ];

  List<Widget> _calendarView(List<Competition> comps, List<Competition> upcoming) {
    final now = DateTime.now();
    final thisMonth = _month.year == now.year && _month.month == now.month;
    final day = _day;
    final List<Competition> shown;
    final String heading;
    if (day != null) {
      shown = comps.where((c) => DateUtils.isSameDay(c.startDate, day)).toList();
      heading = DateFormat('EEE d MMM').format(day);
    } else if (thisMonth) {
      shown = upcoming.take(6).toList();
      heading = 'Coming up';
    } else {
      shown = comps.where((c) => c.startDate.year == _month.year && c.startDate.month == _month.month).toList();
      heading = DateFormat('MMMM y').format(_month);
    }
    return [
      _Calendar(
        month: _month,
        selected: day,
        comps: comps,
        onMonth: (m) => setState(() {
          _month = m;
          _day = null;
        }),
        onDay: (d) => setState(() => _day = (day != null && DateUtils.isSameDay(day, d)) ? null : d),
      ),
      const SizedBox(height: 28),
      FoH2(heading),
      if (shown.isEmpty)
        ClubNote(
          icon: LucideIcons.calendar,
          title: day != null ? 'Nothing on this day' : (thisMonth ? 'Nothing coming up' : 'No events this month'),
          body: day != null ? 'Tap the day again to see what’s coming up.' : 'New competitions show up here as soon as the club adds them.',
        )
      else
        _EventList(shown),
    ];
  }
}

// ── The month ──────────────────────────────────────────────────────────────

class _Calendar extends StatelessWidget {
  const _Calendar({required this.month, required this.selected, required this.comps, required this.onMonth, required this.onDay});
  final DateTime month;
  final DateTime? selected;
  final List<Competition> comps;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final lead = DateTime(month.year, month.month).weekday - 1;
    final cells = [for (var i = 0; i < lead; i++) null, for (var d = 1; d <= days; d++) DateTime(month.year, month.month, d)];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final hasDone = comps.any((c) => _finished(c) && c.startDate.year == month.year && c.startDate.month == month.month);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Expanded(child: Semantics(header: true, child: Text(DateFormat('MMMM y').format(month), style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)))),
                FoPress(
                  label: 'Previous month',
                  onTap: () => onMonth(DateTime(month.year, month.month - 1)),
                  child: Padding(padding: const EdgeInsets.all(6), child: Icon(LucideIcons.chevronLeft, size: 22, color: Fo.green)),
                ),
                const SizedBox(width: 8),
                FoPress(
                  label: 'Next month',
                  onTap: () => onMonth(DateTime(month.year, month.month + 1)),
                  child: Padding(padding: const EdgeInsets.all(6), child: Icon(LucideIcons.chevronRight, size: 22, color: Fo.green)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: Row(children: [
              for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(child: Center(child: Text(w, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)))),
            ]),
          ),
          const SizedBox(height: 4),
          for (var r = 0; r < cells.length ~/ 7; r++)
            Row(children: [
              for (final d in cells.sublist(r * 7, r * 7 + 7)) Expanded(child: d == null ? const SizedBox(height: 48) : _cell(d, today)),
            ]),
          const SizedBox(height: 6),
          Container(height: 0.5, color: Fo.sep),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Row(children: [
              _key(_pink, 'Competition'),
              if (hasDone) ...[const SizedBox(width: 16), _key(_done, 'Finished')],
            ]),
          ),
        ],
      ),
    );
  }

  Widget _key(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ]);

  Widget _cell(DateTime d, DateTime today) {
    final on = comps.where((c) => DateUtils.isSameDay(c.startDate, d)).toList();
    final dot = on.isEmpty ? null : (on.any((c) => !_finished(c)) ? _pink : _done);
    final isToday = DateUtils.isSameDay(d, today);
    final isSelected = selected != null && DateUtils.isSameDay(d, selected);
    final past = d.isBefore(today);
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${DateFormat('EEEE d MMMM').format(d)}${isToday ? ', today' : ''}${on.isEmpty ? '' : ', ${on.map((c) => c.name).join(', ')}'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onDay(d),
        child: SizedBox(
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isToday ? Fo.green : (isSelected ? Fo.tint : null),
                  border: isSelected && !isToday ? Border.all(color: Fo.green, width: 1.5) : null,
                ),
                child: Text(
                  '${d.day}',
                  style: Fo.t(17, weight: isToday || isSelected ? FontWeight.w700 : FontWeight.w400, color: isToday ? Fo.onAccent : (past ? Fo.sec : null), height: 1).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              const SizedBox(height: 3),
              Container(width: 5, height: 5, decoration: BoxDecoration(color: dot ?? const Color(0x00000000), shape: BoxShape.circle)),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Events ─────────────────────────────────────────────────────────────────

class _EventList extends StatelessWidget {
  const _EventList(this.comps);
  final List<Competition> comps;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(children: [for (final (i, c) in comps.indexed) _EventRow(c, last: i == comps.length - 1)]),
      ),
    );
  }
}

class _EventRow extends ConsumerWidget {
  const _EventRow(this.c, {required this.last});
  final Competition c;
  final bool last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = _finished(c);
    final mine = done ? null : ref.watch(myEntryProvider(c.id)).valueOrNull;
    final n = c.entryCount;
    final sub = [
      if (!done) DateFormat('HH:mm').format(c.startDate),
      _format(c),
      if (n != null && n > 0) done ? '$n played' : '$n entered' else if (c.status == 'upcoming') 'Entries not open yet',
    ].join(' · ');

    final (String? label, bool filled, VoidCallback? onTap) = switch (c) {
      _ when mine != null => ('Entered', false, () => context.push('/competitions/${c.id}')),
      _ when c.status == 'open_for_entry' => ('Enter', true, () => showObSheet(context, (_) => CompetitionEntrySheet(competition: c, profile: ref.read(userProfileProvider).valueOrNull))),
      _ when c.status == 'in_progress' => ('Live', false, () => context.push('/competitions/${c.id}')),
      _ when done => ('Results', false, () => context.push('/competitions/${c.id}')),
      _ => (null, false, null),
    };

    return Semantics(
      button: true,
      label: '${c.name}, ${DateFormat('EEEE d MMMM').format(c.startDate)}, $sub',
      child: FoPress(
        button: false,
        onTap: () => context.push('/competitions/${c.id}'),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 48,
                    height: 52,
                    decoration: BoxDecoration(color: done ? _done : _pink, borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // The weekday, or the month for events outside this month.
                        Text(DateFormat(c.startDate.year == DateTime.now().year && c.startDate.month == DateTime.now().month ? 'EEE' : 'MMM').format(c.startDate).toUpperCase(), style: Fo.t(11, weight: FontWeight.w700, color: Fo.onPhotoA(.92), height: 13 / 11, spacing: 0.4)),
                        Text('${c.startDate.day}', style: Fo.t(22, weight: FontWeight.w700, color: Fo.onPhoto, height: 26 / 22).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 76),
                    padding: const EdgeInsets.only(right: 16),
                    decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep, width: 0.5))),
                    child: Row(
                      children: [
                        Expanded(
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.name, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                                  const SizedBox(height: 1),
                                  Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (label != null) ...[
                          const SizedBox(width: 10),
                          FoPress(
                            label: label == 'Enter' ? 'Enter ${c.name}' : (label == 'Entered' ? 'You’re entered in ${c.name}' : '$label for ${c.name}'),
                            onTap: onTap,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Container(
                                height: 30,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(color: filled ? Fo.green : Fo.tint, borderRadius: BorderRadius.circular(15)),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (label == 'Entered') ...[Icon(LucideIcons.check, size: 15, color: Fo.green), const SizedBox(width: 4)],
                                    Text(label, style: Fo.t(15, weight: FontWeight.w600, color: filled ? Fo.onAccent : Fo.green, height: 20 / 15)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
