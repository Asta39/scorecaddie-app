import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/competition.dart';
import '../../core/providers/club_feed_provider.dart';
import '../../providers/auth_providers.dart';
import '../../providers/competition_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_forms.dart' show showObSheet;
import '../onboarding/ob_style.dart';
import '../social/components/club_chip.dart';
import '../social/components/feed_tab.dart' show ClubNote;
import '../social/components/overview_tab.dart' show showClubSwitcher;
import 'competition_detail_screen.dart' show CompetitionEntrySheet;

/// The pink of competition cards, the same in light and dark.
const _pinkTop = Color(0xFFFF6B86);
const _pinkBottom = Color(0xFFD42A48);
const _pinkInk = Color(0xFFC4223F);

String _ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return 'TH';
  return switch (n % 10) { 1 => 'ST', 2 => 'ND', 3 => 'RD', _ => 'TH' };
}

bool _finished(Competition c) => const {'completed', 'closed'}.contains(c.status);

/// One of your finishes: where you came, out of how many, and your score.
typedef _Finish = ({Competition c, LeaderboardRow row, int field});

/// The club's competitions: your season so far, what's coming up (with entry
/// right on the card), and how you finished in the ones you played.
class CompetitionsListScreen extends ConsumerWidget {
  const CompetitionsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeClubProvider);
    final homeAsync = ref.watch(playerHomeClubIdProvider);
    final clubId = active?.clubId ?? homeAsync.valueOrNull;
    final compsAsync = clubId == null ? null : ref.watch(competitionsForClubProvider(clubId));
    final comps = compsAsync?.valueOrNull ?? const <Competition>[];
    final me = ref.watch(authStateProvider).valueOrNull?.id;

    final ahead = comps.where((c) => const {'in_progress', 'open_for_entry', 'upcoming'}.contains(c.status)).toList()
      ..sort((a, b) {
        // Live first, then by date.
        final l = (a.status == 'in_progress' ? 0 : 1).compareTo(b.status == 'in_progress' ? 0 : 1);
        return l != 0 ? l : a.startDate.compareTo(b.startDate);
      });
    final done = comps.where(_finished).toList()..sort((a, b) => b.startDate.compareTo(a.startDate));

    // Your finishes in the eight most recent finished competitions.
    final finishes = <_Finish>[];
    var resultsLoading = false;
    for (final c in done.take(8)) {
      final lb = ref.watch(leaderboardProvider(c.id));
      if (lb.isLoading && !lb.hasValue) resultsLoading = true;
      final rows = lb.valueOrNull ?? const <LeaderboardRow>[];
      final mine = rows.where((r) => r.playerId == me && r.position != null && r.resultStatus == 'active').firstOrNull;
      if (mine != null) finishes.add((c: c, row: mine, field: rows.length));
    }

    final loading = (homeAsync.isLoading && active == null) || ((compsAsync?.isLoading ?? false) && comps.isEmpty);
    final error = (compsAsync?.hasError ?? false) && comps.isEmpty;
    final clubName = active?.clubName ?? comps.firstOrNull?.clubName ?? '';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Ob.textBase,
          child: Stack(children: [
            SafeArea(
              bottom: false,
              child: RefreshIndicator.adaptive(
                edgeOffset: kFoTopBarSpace,
                onRefresh: () async {
                  if (clubId != null) ref.invalidate(competitionsForClubProvider(clubId));
                  for (final c in done.take(8)) {
                    ref.invalidate(leaderboardProvider(c.id));
                  }
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace, 16, 60),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Semantics(header: true, child: Text('Competitions', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
                    ),
                    const SizedBox(height: 28),
                    if (loading)
                      const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
                    else if (clubId == null)
                      const ClubNote(icon: LucideIcons.trophy, title: 'No club yet', body: 'Join your club to see its competitions and enter them here.')
                    else if (error)
                      const ClubNote(icon: LucideIcons.wifiOff, title: 'Can’t load competitions', body: 'Check your connection and pull down to try again.')
                    else if (comps.isEmpty)
                      const ClubNote(icon: LucideIcons.trophy, title: 'No competitions yet', body: 'When the club posts one, it shows up here.')
                    else ...[
                      _Season(finishes: finishes, ahead: ahead, loading: resultsLoading),
                      if (ahead.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        const FoH2('Coming up'),
                        for (final (i, c) in ahead.indexed) ...[
                          if (i > 0) const SizedBox(height: 10),
                          _ComingUpCard(c),
                        ],
                      ],
                      if (finishes.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        const FoH2('Your results'),
                        _Results(finishes),
                      ],
                      if (done.isNotEmpty && finishes.isEmpty && !resultsLoading) ...[
                        const SizedBox(height: 28),
                        const FoH2('Results'),
                        _Finished(done.take(6).toList()),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            FoTopBar(actions: [
              if (clubName.isNotEmpty) ClubChip(clubName, onTap: () => showClubSwitcher(context, ref)),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ── Your season ────────────────────────────────────────────────────────────

class _Season extends ConsumerWidget {
  const _Season({required this.finishes, required this.ahead, required this.loading});
  final List<_Finish> finishes;
  final List<Competition> ahead;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = DateTime.now().year;
    final season = finishes.where((f) => f.c.startDate.year == year).toList();
    final left = ahead.where((c) => c.startDate.year == year).length;
    final entered = ahead.where((c) => ref.watch(myEntryProvider(c.id)).valueOrNull != null).length;

    final best = season.isEmpty ? null : season.reduce((a, b) => a.row.position! <= b.row.position! ? a : b);
    final stroke = season.where((f) => f.row.netScore != null && f.c.competitionType != 'stableford').toList();
    final points = season.where((f) => f.row.stablefordPoints != null && f.c.competitionType == 'stableford').toList();
    final (String avgLabel, String avgValue, String avgSub) = stroke.isNotEmpty
        ? ('Average net', (stroke.fold<double>(0, (a, f) => a + f.row.netScore!) / stroke.length).toStringAsFixed(1), '${stroke.length} stroke play')
        : points.isNotEmpty
            ? ('Average points', (points.fold<int>(0, (a, f) => a + f.row.stablefordPoints!) / points.length).toStringAsFixed(1), '${points.length} Stableford')
            : ('Average net', '–', 'No stroke play yet');
    // Share of each field you finished ahead of, averaged.
    final beat = season.isEmpty
        ? null
        : season.fold<double>(0, (a, f) => a + (f.field <= 1 ? 0 : (f.field - f.row.position!) / (f.field - 1))) / season.length;
    final caption = [
      if (beat != null) 'Ahead of ${(beat * 100).round()}% of the field',
      if (left > 0) '$left more this year' else 'No more this year',
    ].join(' · ');

    return Semantics(
      container: true,
      label: 'Your $year season',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text('Your $year season', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
                Text(loading && season.isEmpty ? '' : '${season.length} played', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
              ],
            ),
            const SizedBox(height: 14),
            if (loading && season.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: Center(child: CupertinoActivityIndicator()))
            else if (season.isEmpty)
              Text(
                left > 0 ? 'You haven’t played a competition this year. Enter one below and your finishes show up here.' : 'You haven’t played a competition this year.',
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _metric('Best finish', '${best!.row.position}${_ordinal(best.row.position!).toLowerCase()}', best.c.name, Fo.green),
                  const SizedBox(width: 8),
                  _metric(avgLabel, avgValue, avgSub, Fo.blue),
                  const SizedBox(width: 8),
                  _metric('Coming up', '${ahead.length}', entered == 0 ? 'None entered' : '$entered entered', Fo.orange),
                ],
              ),
              const SizedBox(height: 14),
              if (beat != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: Stack(children: [
                      Positioned.fill(child: ColoredBox(color: Fo.track)),
                      FractionallySizedBox(widthFactor: beat.clamp(0.02, 1.0), heightFactor: 1, child: ColoredBox(color: Fo.green)),
                    ]),
                  ),
                ),
              const SizedBox(height: 6),
              Text(caption, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value, String sub, Color color) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, weight: FontWeight.w600, color: color, height: 18 / 13)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
          ],
        ),
      );
}

// ── Coming up ──────────────────────────────────────────────────────────────

class _ComingUpCard extends ConsumerWidget {
  const _ComingUpCard(this.c);
  final Competition c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final entered = ref.watch(myEntryProvider(c.id)).valueOrNull != null;
    final sheet = ref.watch(startingSheetProvider(c.id)).valueOrNull ?? const <StartingSheetRow>[];
    final places = sheet.length;
    final taken = sheet.where((r) => r.playerId != null).length;
    final live = c.status == 'in_progress';
    final open = c.status == 'open_for_entry';
    final thisMonth = c.startDate.year == now.year && c.startDate.month == now.month;
    final fee = c.entryFee > 0 ? '${c.currency} ${NumberFormat.decimalPattern().format(c.entryFee)}' : 'Free entry';

    final field = places > 0
        ? '$taken of $places places taken'
        : (c.entryCount ?? 0) > 0
            ? '${c.entryCount} entered'
            : null;
    final close = live
        ? 'Live now'
        : open
            ? (c.entryDeadline == null ? 'Open for entry' : 'Closes ${DateFormat('EEE HH:mm').format(c.entryDeadline!)}')
            : 'Entries not open yet';

    void details([String? tab]) => context.push(tab == null ? '/competitions/${c.id}' : '/competitions/${c.id}?tab=$tab');

    final (String primary, bool solid, VoidCallback onPrimary, String? second, VoidCallback? onSecond) = switch (c.status) {
      'in_progress' => ('Leaderboard', true, () => details('results'), 'Start sheet', () => details('sheet')),
      'open_for_entry' when entered => ('✓ Entered', false, () => details(), 'Tee time', () => details('sheet')),
      'open_for_entry' => ('Enter', true, () => showObSheet(context, (_) => CompetitionEntrySheet(competition: c, profile: ref.read(userProfileProvider).valueOrNull)), 'Field', () => details('sheet')),
      _ => ('Details', false, () => details(), null, null),
    };

    const white = Colors.white;
    final soft = white.withValues(alpha: .88);

    return Semantics(
      container: true,
      label: '${c.name}, ${DateFormat('EEEE d MMMM').format(c.startDate)}, ${c.formatLabel}. $close',
      child: FoPress(
        onTap: () => details(),
        button: false,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(begin: Alignment(-.6, -1), end: Alignment(.6, 1), colors: [_pinkTop, _pinkBottom]),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 52,
                      height: 58,
                      decoration: BoxDecoration(color: white.withValues(alpha: .22), borderRadius: BorderRadius.circular(14)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text((thisMonth ? DateFormat('EEE') : DateFormat('MMM')).format(c.startDate).toUpperCase(), style: Fo.t(11, weight: FontWeight.w700, color: white, height: 13 / 11, spacing: .4)),
                        Text('${c.startDate.day}', style: Fo.t(24, weight: FontWeight.w700, color: white, height: 28 / 24)),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            if (live) ...[const _LiveDot(), const SizedBox(width: 6)],
                            Flexible(child: Text(live ? 'Live · ${c.formatLabel}' : c.formatLabel, style: Fo.t(13, weight: FontWeight.w600, color: soft, height: 18 / 13))),
                          ]),
                          const SizedBox(height: 1),
                          Text(c.name, style: Fo.t(22, weight: FontWeight.w700, color: white, height: 27 / 22, spacing: -0.2)),
                          const SizedBox(height: 1),
                          Text('Tees from ${DateFormat.Hm().format(c.startDate)} · $fee', style: Fo.t(15, color: soft, height: 20 / 15)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(children: [
                if (field != null) Expanded(child: Text(field, style: Fo.t(13, color: soft, height: 18 / 13))) else const Spacer(),
                Text(close, style: Fo.t(13, color: soft, height: 18 / 13)),
              ]),
              if (places > 0) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: Stack(children: [
                      Positioned.fill(child: ColoredBox(color: white.withValues(alpha: .28))),
                      FractionallySizedBox(widthFactor: (taken / places).clamp(0.0, 1.0), heightFactor: 1, child: const ColoredBox(color: white)),
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: _button(primary, solid ? white : (primary.startsWith('✓') ? white.withValues(alpha: .92) : white.withValues(alpha: .2)), solid || primary.startsWith('✓') ? _pinkInk : white, onPrimary)),
                if (second != null) ...[
                  const SizedBox(width: 10),
                  Expanded(child: _button(second, white.withValues(alpha: .2), white, onSecond!)),
                ],
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(String label, Color bg, Color fg, VoidCallback onTap) => FoPress(
        onTap: onTap,
        label: label.replaceAll('✓ ', ''),
        child: Container(
          height: 44,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(22)),
          alignment: Alignment.center,
          child: Text(label, style: Fo.t(17, weight: FontWeight.w600, color: fg, height: 22 / 17)),
        ),
      );
}

/// A white dot that breathes while a competition is on.
class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const dot = SizedBox(width: 8, height: 8, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle)));
    if (MediaQuery.disableAnimationsOf(context)) return dot;
    return AnimatedBuilder(animation: _c, builder: (_, child) => Opacity(opacity: .35 + .65 * (1 - (2 * _c.value - 1).abs()), child: child), child: dot);
  }
}

// ── Your results ───────────────────────────────────────────────────────────

class _Results extends StatelessWidget {
  const _Results(this.finishes);
  final List<_Finish> finishes;

  @override
  Widget build(BuildContext context) {
    final bestPos = finishes.map((f) => f.row.position!).reduce((a, b) => a < b ? a : b);
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(children: [
          for (final (i, f) in finishes.indexed) _ResultRow(f, best: f.row.position == bestPos, last: i == finishes.length - 1),
        ]),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow(this.f, {required this.best, required this.last});
  final _Finish f;
  final bool best;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final pos = f.row.position!;
    final stableford = f.c.competitionType == 'stableford';
    final score = stableford
        ? (f.row.stablefordPoints == null ? '' : '${f.row.stablefordPoints} pts')
        : f.row.netScore != null
            ? 'Net ${f.row.netScore!.round()}'
            : f.row.grossScore != null
                ? 'Gross ${f.row.grossScore}'
                : '';
    final share = f.field == 0 ? 100 : (pos / f.field * 100).ceil();
    final standing = pos == 1 ? 'Winner' : share <= 50 ? 'Top $share%' : '$pos of ${f.field}';

    return Semantics(
      button: true,
      label: '${f.c.name}, $pos${_ordinal(pos).toLowerCase()} of ${f.field}, $score',
      excludeSemantics: true,
      child: FoPress(
        onTap: () => context.push('/competitions/${f.c.id}?tab=results'),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: best ? Fo.green : Fo.fill, borderRadius: BorderRadius.circular(12)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('$pos', style: Fo.t(18, weight: FontWeight.w700, color: best ? Fo.onAccent : Ob.cream, height: 22 / 18).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(_ordinal(pos), style: Fo.t(10, weight: FontWeight.w700, color: best ? Fo.onAccent : Ob.cream, height: 12 / 10)),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 72),
                  padding: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep, width: 0.5))),
                  child: Row(children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(f.c.name, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                          const SizedBox(height: 1),
                          Text('${DateFormat('EEE d MMM').format(f.c.startDate)} · ${f.field} ${f.field == 1 ? 'player' : 'players'}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(score, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                      Text(standing, style: Fo.t(13, weight: FontWeight.w600, color: best ? Fo.green : Fo.sec, height: 18 / 13)),
                    ]),
                    const SizedBox(width: 6),
                    Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Finished competitions you didn't play: just the list, to see results.
class _Finished extends StatelessWidget {
  const _Finished(this.list);
  final List<Competition> list;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, c) in list.indexed)
              FoPress(
                label: '${c.name}, results',
                onTap: () => context.push('/competitions/${c.id}?tab=results'),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 60),
                  margin: const EdgeInsets.only(left: 16),
                  padding: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(border: i == list.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep, width: 0.5))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(c.name, style: Fo.t(17, height: 22 / 17)),
                        Text('${DateFormat('EEE d MMM').format(c.startDate)} · ${c.formatLabel}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                      ]),
                    ),
                    Text('Results', style: Fo.t(15, color: Fo.green)),
                    const SizedBox(width: 4),
                    Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                  ]),
                ),
              ),
          ]),
        ),
      );
}
