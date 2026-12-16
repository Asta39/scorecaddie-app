import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import '../provider/coach_dashboard_screen.dart' show nextOccurrence;
import 'session_row.dart';

const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// Every session a coach has open, soonest first, narrowed by kind.
class CoachPublicSessionsScreen extends ConsumerStatefulWidget {
  final String coachId;
  const CoachPublicSessionsScreen({super.key, required this.coachId});

  @override
  ConsumerState<CoachPublicSessionsScreen> createState() => _CoachPublicSessionsScreenState();
}

class _CoachPublicSessionsScreenState extends ConsumerState<CoachPublicSessionsScreen> {
  String _kind = 'All';

  @override
  Widget build(BuildContext context) {
    final coach = ref.watch(specificProviderProvider(widget.coachId)).valueOrNull;
    final async = ref.watch(providerSessionsProvider(widget.coachId));
    final mine = ref.watch(playerEnrollmentsProvider).valueOrNull ?? const [];
    final first = (coach?.name ?? 'Coach').split(' ').first;

    // Open to players: running or full, but not someone's own private lesson.
    final open = [
      for (final s in async.valueOrNull ?? const <CoachingSession>[])
        if ((s.status == 'active' || s.status == 'full') && !(s.maxPlayers <= 1 && s.enrollmentCount >= 1))
          if (nextOccurrence(s) case final at?) (s, at),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final kinds = ['All', ...{for (final (s, _) in open) s.sessionType}];
    final kind = kinds.contains(_kind) ? _kind : 'All';
    final shown = open.where((e) => kind == 'All' || e.$1.sessionType == kind).toList();
    final places = open.where((e) => e.$1.status == 'active' && e.$1.enrollmentCount < e.$1.maxPlayers).length;

    return FoPage(
      onRefresh: () async => ref.invalidate(providerSessionsProvider(widget.coachId)),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('$first’s sessions', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            if (open.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                '${open.length} ${open.length == 1 ? 'session' : 'sessions'} · ${places == 0 ? 'all full' : '$places with places'}',
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 24),
        if (kinds.length > 2) ...[
          _KindControl(kinds: kinds, selected: kind, onChanged: (k) => setState(() => _kind = k)),
          const SizedBox(height: 16),
        ],
        if (async.isLoading && open.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (shown.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Column(children: [
              Icon(LucideIcons.calendar, size: 28, color: Fo.sec),
              const SizedBox(height: 10),
              Text('Nothing open right now', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
              const SizedBox(height: 2),
              Text('$first hasn’t opened any sessions. Check back soon.', textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          )
        else
          FoRowsCard(children: [
            for (final (i, (s, at)) in shown.indexed)
              CoachSessionRow(
                s,
                at,
                color: sessionTileColors[i % sessionTileColors.length],
                showType: kind == 'All' && kinds.length > 2,
                booked: mine.any((m) => m['session_id'] == s.id),
                onTap: () => context.push('/marketplace/coach/${widget.coachId}/session/${s.id}/book'),
              ),
          ]),
      ],
    );
  }
}

class _KindControl extends StatelessWidget {
  const _KindControl({required this.kinds, required this.selected, required this.onChanged});
  final List<String> kinds;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          for (final k in kinds)
            Expanded(
              child: Semantics(
                button: true,
                selected: k == selected,
                label: k,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (k == selected) return;
                    HapticFeedback.selectionClick();
                    onChanged(k);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: k == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(k, style: Fo.t(15, weight: k == selected ? FontWeight.w600 : FontWeight.w500, color: k == selected ? _segSelFg : null, height: 20 / 15)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}
