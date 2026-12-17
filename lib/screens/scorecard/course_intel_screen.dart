import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:go_router/go_router.dart';

import '../../core/database/database.dart' as db;
import '../../core/providers/club_feed_provider.dart' show homeClubNameProvider;
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import 'round_setup_modal.dart';
import '../../core/utils/tee_rating.dart';

typedef _Intel = ({db.Course course, List<db.CourseHole> holes, List<db.Tee> tees});

final _intelProvider = FutureProvider.autoDispose.family<_Intel, int>((ref, id) async {
  final d = ref.watch(databaseProvider);
  final r = await Future.wait([d.getCourse(id), d.getHolesForCourse(id, deduplicate: false), d.getTeesForCourse(id)]);
  return (course: r[0] as db.Course, holes: r[1] as List<db.CourseHole>, tees: r[2] as List<db.Tee>);
});

/// The colour of a tee marker, from its name ("White", "Simba Gold").
Color teeColor(String name) {
  final n = name.toLowerCase();
  if (n.contains('white')) return const Color(0xFFFFFFFF);
  if (n.contains('yellow') || n.contains('gold')) return const Color(0xFFFFCC00);
  if (n.contains('red')) return const Color(0xFFFF3B30);
  if (n.contains('blue')) return const Color(0xFF007AFF);
  if (n.contains('green')) return const Color(0xFF34C759);
  if (n.contains('black')) return const Color(0xFF1C1C1E);
  if (n.contains('simba')) return const Color(0xFFFF9500);
  return const Color(0xFF8E8E93);
}

final _yd = NumberFormat.decimalPattern('en');

/// A course before you play it (Player · Course on the design canvas): its
/// par and length, the mix of holes, the tees with their ratings, and each
/// hole, with Play this course pinned at the bottom.
class CourseIntelScreen extends ConsumerWidget {
  final int courseId;

  const CourseIntelScreen({super.key, required this.courseId});

  void _start(BuildContext context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => RoundSetupModal(courseId: courseId),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_intelProvider(courseId));
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: Stack(children: [
          async.when(
            loading: () => const Center(child: CupertinoActivityIndicator()),
            error: (e, _) => ListView(
              padding: EdgeInsets.fromLTRB(16, top + kFoTopBarSpace + 12, 16, 40),
              children: [
                Text('Couldn’t load this course', style: Fo.t(22, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Go back and try again.', style: Fo.t(15, color: Fo.sec)),
              ],
            ),
            data: (d) => _content(context, d, top, bottom),
          ),
          if (async.hasValue)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                // The page colour fades in behind the button so text scrolling under it doesn't show beside it.
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Ob.bg.withValues(alpha: 0), Ob.bg.withValues(alpha: .92), Ob.bg],
                    stops: const [0, .45, 1],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 28, 16, bottom + 12),
                  child: FoPill(label: 'Play this course', icon: LucideIcons.flag, background: Ob.lime, foreground: Ob.ink, onTap: () => _start(context)),
                ),
              ),
            ),
          FoTopBar(actions: [
            if (async.valueOrNull?.course case final c?)
              FoRoundButton(LucideIcons.share, 'Share course', () {
                final par = c.par18 == null ? '' : ' · Par ${c.par18}';
                Share.share('${c.name}$par · ${c.totalHoles} holes\n${c.location}\n\nScored on ScoreCaddie', subject: c.name);
              }),
          ]),
        ]),
      ),
    );
  }

  Widget _content(BuildContext context, _Intel d, double top, double bottom) {
    final c = d.course;

    // Holes come per tee; show the longest tee that has them.
    final tees = [...d.tees]..sort((a, b) => (a.yardage ?? 0).compareTo(b.yardage ?? 0));
    final teeIds = {for (final h in d.holes) h.teeId};
    final holeTee = tees.reversed.where((t) => teeIds.contains(t.id)).firstOrNull;
    final unique = <int, db.CourseHole>{};
    for (final h in d.holes.where((h) => holeTee == null || h.teeId == holeTee.id)) {
      unique.putIfAbsent(h.holeNumber, () => h);
    }
    final holes = unique.values.toList()..sort((a, b) => a.holeNumber.compareTo(b.holeNumber));

    final p3 = holes.where((h) => h.par == 3).length, p4 = holes.where((h) => h.par == 4).length, p5 = holes.where((h) => h.par == 5).length;
    final longest = tees.isEmpty ? 0 : (tees.last.yardage ?? 0);
    final par = c.par18 ?? (holes.isEmpty ? null : holes.fold<int>(0, (s, h) => s + h.par));
    final place = [c.location, if ((c.city ?? '').isNotEmpty && c.city != c.location) c.city].join(', ');

    return ListView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: EdgeInsets.fromLTRB(16, top + kFoTopBarSpace, 16, bottom + 90),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(c.name, style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
                const SizedBox(height: 4),
                Text([place, if (par != null) 'Par $par', '${c.totalHoles} holes'].where((s) => s.isNotEmpty).join(' · '), style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
              ]),
            ),
            const SizedBox(width: 12),
            FoCrest(c.name, size: 64, radius: 16),
          ]),
        ),
        _PartnerCard(courseId: c.supabaseId, courseName: c.name),
        const SizedBox(height: 28),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 8, child: _stat(par == null ? '—' : '$par', null, 'Par')),
            const SizedBox(width: 10),
            Expanded(flex: 8, child: _stat('${c.totalHoles}', null, 'Holes')),
            const SizedBox(width: 10),
            Expanded(flex: 14, child: _stat(longest == 0 ? '—' : _yd.format(longest), longest == 0 ? null : ' yd', 'Longest')),
          ]),
        ),
        if (holes.isNotEmpty) ...[
          _header('Par mix'),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Semantics(
              label: '$p3 par 3s, $p4 par 4s, $p5 par 5s',
              excludeSemantics: true,
              child: Column(children: [
                Row(children: [
                  for (final (i, n) in [p3, p4, p5].indexed)
                    if (n > 0) ...[
                      if (i > 0 && [p3, p4, p5].sublist(0, i).any((x) => x > 0)) const SizedBox(width: 3),
                      Expanded(flex: n, child: Container(height: 8, decoration: BoxDecoration(color: Ob.lime, borderRadius: BorderRadius.circular(4)))),
                    ],
                ]),
                const SizedBox(height: 10),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (n, label) in [(p3, 'par 3s'), (p4, 'par 4s'), (p5, 'par 5s')])
                    if (n > 0)
                      Expanded(
                        flex: n,
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '$n ', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                            TextSpan(text: label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          softWrap: false,
                        ),
                      ),
                ]),
              ]),
            ),
          ),
        ],
        if (tees.isNotEmpty) ...[
          _header('Tees'),
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: ColoredBox(
              color: Ob.cardFill,
              child: Column(children: [for (final (i, t) in tees.indexed) _teeRow(t, last: i == tees.length - 1)]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text('Course rating on the right, with slope under it.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          ),
        ],
        if (holes.isNotEmpty) ...[
          _header('Hole by hole', link: 'See all ${holes.length}', onLink: () => _allHoles(context, holes, holeTee)),
          SizedBox(
            height: 112,
            child: OverflowBox(
              maxWidth: MediaQuery.sizeOf(context).width,
              alignment: Alignment.centerLeft,
              // Runs past the right edge of the page, so the row reads as scrollable.
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 32),
                physics: const BouncingScrollPhysics(),
                itemCount: holes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => _holeCard(holes[i]),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _stat(String value, String? unit, String label) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
      child: Semantics(
        label: '$label: $value${unit ?? ''}',
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: value, style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28)),
              if (unit != null) TextSpan(text: unit, style: Fo.t(15, weight: FontWeight.w600, color: Fo.sec)),
            ])),
          ),
          const SizedBox(height: 2),
          Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]),
      ),
    );
  }

  Widget _header(String title, {String? link, VoidCallback? onLink}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 10),
      child: Row(children: [
        Expanded(child: Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
        if (link != null)
          Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onLink,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: Text(link, style: Fo.t(17, color: Ob.lime))),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _teeRow(db.Tee t, {required bool last}) {
    final yards = t.yardage == null ? 'Length not set' : '${_yd.format(t.yardage)} yards';
    return Semantics(
      label: '${t.name} tees, $yards, course rating ${t.courseRating.toStringAsFixed(1)}, slope ${t.slopeRating}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(children: [
          SizedBox(
            width: 30,
            height: 30,
            child: Center(
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: teeColor(t.name), shape: BoxShape.circle, border: Border.all(color: Fo.sep)),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 62),
              padding: const EdgeInsets.only(right: 16),
              decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(t.name, style: Fo.t(17, height: 22 / 17)),
                    const SizedBox(height: 1),
                    Text(yards, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  ]),
                ),
                if (t.hasPublishedRating) Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  Text(t.courseRating.toStringAsFixed(1), style: Fo.t(17, height: 22 / 17)),
                  const SizedBox(height: 1),
                  Text('Slope ${t.slopeRating}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _holeCard(db.CourseHole h) {
    return Container(
      width: 132,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Hole ${h.holeNumber}', style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
        Text('Par ${h.par}', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)),
        Text(h.distance == null ? '—' : '${h.distance} yd', style: Fo.t(15, height: 20 / 15)),
        if (h.handicapIndex != null) Text('Stroke index ${h.handicapIndex}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ]),
    );
  }

  void _allHoles(BuildContext context, List<db.CourseHole> holes, db.Tee? tee) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Ob.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .85,
        maxChildSize: .95,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.paddingOf(ctx).bottom + 24),
          children: [
            Center(child: Container(width: 36, height: 5, decoration: BoxDecoration(color: Fo.sep, borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Hole by hole', style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28)),
            ),
            if (tee != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                child: Text('Yardages from the ${tee.name} tees', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
              ),
            const SizedBox(height: 16),
            FoList([
              for (final h in holes)
                FoRow(
                  'Par ${h.par}',
                  leading: SizedBox(width: 30, child: Text('${h.holeNumber}', textAlign: TextAlign.center, style: Fo.t(17, weight: FontWeight.w700, color: Ob.lime))),
                  semanticLabel: ['Hole ${h.holeNumber}, par ${h.par}', if (h.distance != null) '${h.distance} yards', if (h.handicapIndex != null) 'stroke index ${h.handicapIndex}'].join(', '),
                  subtitle: h.handicapIndex == null ? null : 'Stroke index ${h.handicapIndex}',
                  value: h.distance == null ? null : '${h.distance} yd',
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// On a partner of the player's home club: the reciprocal fee and visits
/// left (or why the rate doesn't apply), with a way to book.
class _PartnerCard extends ConsumerWidget {
  const _PartnerCard({required this.courseId, required this.courseName});
  final String? courseId;
  final String courseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (courseId: courseId, courseName: courseName);
    final partner = ref.watch(reciprocalPartnerForCourseProvider(key));
    final line = ref.watch(reciprocalCourseLineProvider(key));
    if (partner == null || line == null) return const SizedBox.shrink();
    final home = ref.watch(homeClubNameProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Semantics(
        button: true,
        label: 'Reciprocal partner of ${home ?? 'your club'}. $line. Book a tee time',
        excludeSemantics: true,
        child: FoPress(
          onTap: () => context.push('/book-tee-time', extra: {'courseName': courseName}),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              const FoTile(FoTone.green, LucideIcons.ticket, size: 36, radius: 10, iconSize: 19),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Partner of ${home ?? 'your club'}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  Text(line, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
                ]),
              ),
              const SizedBox(width: 8),
              Text('Book', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
              Icon(LucideIcons.chevronRight, size: 16, color: Fo.green),
            ]),
          ),
        ),
      ),
    );
  }
}
