import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/models/coaching_summary.dart';
import '../core/utils/calendar_helper.dart';
import '../providers/app_providers.dart';
import '../screens/marketplace/caddie_marketplace_screen.dart';
import '../screens/onboarding/ob_app.dart';
import 'folio/folio.dart';
import '../screens/onboarding/ob_style.dart';

/// The player's coaching on the You tab: what's next, what's coming, and
/// what's done. A way to find a coach when there's nothing booked.
class CoachingPanel extends ConsumerWidget {
  const CoachingPanel({super.key});

  static String _hm(String t) => t.length >= 5 ? t.substring(0, 5) : t;

  static String _when(CoachingOccurrenceDetail o) {
    final today = DateUtils.isSameDay(o.date, DateTime.now());
    return '${today ? 'Today' : DateFormat('EEE d MMM').format(o.date)} · ${_hm(o.startTime)}';
  }

  static void _findCoach(BuildContext context, WidgetRef ref) {
    ref.read(marketplaceRoleFilterProvider.notifier).state = 'coach';
    context.push('/pros', extra: {'role': 'coach'});
  }

  Widget _addToCalendar(CoachingOccurrenceDetail o) => IconButton(
        tooltip: 'Add to calendar',
        onPressed: () => CalendarHelper.addSessionToCalendar(
          sessionName: o.sessionName,
          location: o.location,
          date: o.date,
          startTime: o.startTime,
          durationMinutes: o.durationMinutes,
        ),
        icon: Icon(LucideIcons.calendarPlus, size: 20, color: Ob.creamA(.6)),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(playerCoachingSummaryStreamProvider);
    final summary = async.valueOrNull;

    if (summary == null) {
      if (async.isLoading) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CupertinoActivityIndicator(color: Ob.lime)));
      }
      return ObGroup(header: 'Coaching', children: [
        ObRow('Couldn’t load your coaching', subtitle: 'Tap to try again', onTap: () => ref.invalidate(playerCoachingSummaryStreamProvider)),
      ]);
    }

    if (summary.upcoming.isEmpty && summary.past.isEmpty) {
      return ObGroup(header: 'Coaching', children: [
        ObRow('Find a coach',
            subtitle: 'Lessons you book show up here',
            leading: const ObRowIcon(LucideIcons.graduationCap, Ob.lime),
            onTap: () => _findCoach(context, ref)),
      ]);
    }

    final next = summary.nextSession;
    final later = summary.upcoming.where((o) => o.id != next?.id).take(3).toList();
    final sessions = {for (final o in summary.upcoming) o.sessionId}.length;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (next != null)
        ObGroup(
          header: 'Coaching',
          footer: '${summary.upcoming.length} ${summary.upcoming.length == 1 ? 'date' : 'dates'} booked'
              '${sessions > 1 ? ' across $sessions sessions' : ''}.',
          children: [
            ObRow(
              next.sessionName,
              subtitle: 'Next: ${_when(next)}\nCoach ${next.coachName} · ${next.location}',
              leading: const ObRowIcon(LucideIcons.calendar, Ob.lime),
              trailing: _addToCalendar(next),
              onTap: () => context.push('/coaching/session/${next.sessionId}'),
            ),
            for (final o in later)
              ObRow(_when(o), subtitle: o.sessionId == next.sessionId ? null : o.sessionName, onTap: () => context.push('/coaching/session/${o.sessionId}')),
          ],
        ),
      if (summary.past.isNotEmpty) ...[
        const SizedBox(height: 22),
        ObGroup(header: 'Done', children: [
          for (final o in summary.past.take(3))
            ObRow(
              o.sessionName,
              subtitle: '${DateFormat('EEE d MMM').format(o.date)} · Coach ${o.coachName}',
              value: switch (o.attended) { true => 'Attended', false => 'Missed', null => null },
              valueColor: o.attended == false ? Ob.warn : null,
              onTap: () => context.push('/coaching/session/${o.sessionId}'),
            ),
        ]),
      ],
      const SizedBox(height: 22),
      ObGroup(children: [ObRow('Find another coach', titleColor: Ob.lime, onTap: () => _findCoach(context, ref))]),
    ]);
  }
}

/// Coaching on the You tab, as a teal card (design canvas, Player · You):
/// the next lesson if one is booked, otherwise a way to find a coach.
class CoachingCard extends ConsumerWidget {
  const CoachingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(playerCoachingSummaryStreamProvider);
    final summary = async.valueOrNull;
    final next = summary?.nextSession;

    final String title;
    final String sub;
    final Widget actions;
    const teal = Color(0xFF178EA4);
    void findCoach() => CoachingPanel._findCoach(context, ref);

    if (summary == null && async.hasError) {
      title = 'Couldn’t load coaching';
      sub = 'Tap Try again, or check your connection';
      actions = FoPill(label: 'Try again', height: 40, fontSize: 15, background: Colors.white, foreground: teal, onTap: () => ref.invalidate(playerCoachingSummaryStreamProvider));
    } else if (next == null) {
      title = 'Find a coach';
      sub = 'Lessons you book show up here';
      actions = Row(children: [
        Expanded(child: FoPill(label: 'Browse coaches', height: 40, fontSize: 15, background: Colors.white, foreground: teal, onTap: findCoach)),
        const SizedBox(width: 10),
        Expanded(child: FoPill(label: 'Range sessions', height: 40, fontSize: 15, background: Colors.white.withValues(alpha: .2), foreground: Colors.white, onTap: () => context.push('/range'))),
      ]);
    } else {
      final more = summary!.upcoming.length - 1;
      title = next.sessionName;
      sub = 'Next: ${CoachingPanel._when(next)} · Coach ${next.coachName}${more > 0 ? ' · $more more booked' : ''}';
      actions = Row(children: [
        Expanded(child: FoPill(label: 'See lesson', height: 40, fontSize: 15, background: Colors.white, foreground: teal, onTap: () => context.push('/coaching/session/${next.sessionId}'))),
        const SizedBox(width: 10),
        Expanded(child: FoPill(label: 'Browse coaches', height: 40, fontSize: 15, background: Colors.white.withValues(alpha: .2), foreground: Colors.white, onTap: findCoach)),
      ]);
    }

    return FoSection(
      title: 'Coaching',
      tone: FoTone.teal,
      icon: LucideIcons.graduationCap,
      child: FoGradCard(
        tone: FoTone.teal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            container: true,
            label: '$title. $sub',
            excludeSemantics: true,
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(14)),
                child: const Icon(LucideIcons.graduationCap, size: 24, color: Colors.white),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 28 / 22)),
                  const SizedBox(height: 1),
                  Text(sub, style: Fo.t(15, color: Fo.onPhotoA(.92), height: 20 / 15)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          actions,
        ]),
      ),
    );
  }
}
