import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/providers/club_feed_provider.dart';
import '../../core/utils/rating_summary.dart';
import '../../core/services/interaction_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../onboarding/ob_app.dart';
import '../onboarding/ob_forms.dart';
import '../onboarding/ob_style.dart';

final marketplaceRoleFilterProvider = StateProvider<String>((ref) => 'all');

const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));
const _coachInk = ObColor(Color(0xFF127F93), Color(0xFF45C6DC));
const _star = ObColor(Color(0xFFF5B400), Color(0xFFFFD60A));
const _gain = ObColor(Color(0xFF15803D), Color(0xFF30D158));
const _coachTile = [Color(0xFF45C6DC), Color(0xFF178EA4)];
const _caddieTile = [Color(0xFF7FD14A), Color(0xFF2E7D1F)];
const _avatarColors = [Color(0xFF178EA4), Color(0xFFEE7A00), Color(0xFF4D4AC8), Color(0xFFE5304F), Color(0xFFAF52DE), Color(0xFF2E7D1F), Color(0xFF8E8E93)];

final _kes = NumberFormat('#,###');

bool _isCoach(db.Provider p) => p.role.toLowerCase() == 'coach';

List<String> _list(String? json) {
  try {
    return (jsonDecode(json ?? '[]') as List).whereType<String>().where((s) => s.trim().isNotEmpty).toList();
  } catch (_) {
    return const [];
  }
}

/// What a caddie's level reads as. The server keeps a level, not years.
String? _caddieLevel(db.Provider p) => switch (p.experience) {
  >= 10 => 'Expert caddie',
  >= 5 => 'Experienced caddie',
  _ => null,
};

/// "Swing and short game" from ["Swing", "Short game"].
String? _specs(db.Provider p) {
  final s = _list(p.specializationsJson);
  if (s.isEmpty) return null;
  final shown = s.take(2).toList();
  return shown.length == 2 ? '${shown[0]} and ${shown[1].toLowerCase()}' : shown.first;
}

/// Find a caddie or coach at your club: who's at the club right now, then
/// the coaches and caddies, then pros at other clubs.
class CaddieMarketplaceScreen extends ConsumerStatefulWidget {
  final String initialRole;

  const CaddieMarketplaceScreen({super.key, this.initialRole = 'all'});

  @override
  ConsumerState<CaddieMarketplaceScreen> createState() => _CaddieMarketplaceScreenState();
}

class _CaddieMarketplaceScreenState extends ConsumerState<CaddieMarketplaceScreen> {
  static const _personalities = ['Talkative & Fun', 'Strategic', 'Quiet & Focused', 'Laid-back'];
  static const _prices = [1000.0, 2000.0, 3000.0];

  late String _role = widget.initialRole;
  final _search = TextEditingController();
  String _query = '';
  double? _maxPrice;
  int? _minYears;
  String? _personality;
  String? _course;

  bool get _filtered => _maxPrice != null || _minYears != null || _personality != null || _course != null;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(db.Provider p) {
    if (_role != 'all' && p.role.toLowerCase() != _role) return false;
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty && !p.name.toLowerCase().contains(q) && !(p.specializationsJson ?? '').toLowerCase().contains(q) && !p.coursesJson.toLowerCase().contains(q)) {
      return false;
    }
    if (_minYears != null && p.experience < _minYears!) return false;
    if (_personality != null && p.personalityType != _personality) return false;
    if (_course != null && !p.coursesJson.contains(_course!)) return false;
    if (_maxPrice != null && (p.price ?? 0) > _maxPrice!) return false;
    return true;
  }

  bool _atClub(db.Provider p, String club) {
    final c = club.toLowerCase();
    return p.coursesJson.toLowerCase().contains(c) || (p.coachingLocation ?? '').toLowerCase().contains(c);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(marketplaceRoleFilterProvider, (prev, next) {
      if (next != _role) setState(() => _role = next);
    });

    final club = ref.watch(activeClubProvider);
    final async = ref.watch(allProvidersProvider);
    final all = async.valueOrNull ?? const <db.Provider>[];
    int rank(db.Provider p) => p.totalReviews > 0 ? 0 : 1;
    final sorted = [...all]
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        final av = (b.isAvailable ? 1 : 0).compareTo(a.isAvailable ? 1 : 0);
        if (av != 0) return av;
        return b.rating.compareTo(a.rating);
      });
    final here = club == null ? sorted : sorted.where((p) => _atClub(p, club.clubName)).toList();
    final elsewhere = club == null ? const <db.Provider>[] : sorted.where((p) => !_atClub(p, club.clubName)).toList();
    final coachesHere = here.where(_isCoach).length;
    final caddiesHere = here.length - coachesHere;

    final shownHere = here.where(_matches).toList();
    final coaches = shownHere.where(_isCoach).toList();
    final caddies = shownHere.where((p) => !_isCoach(p)).toList();
    final others = elsewhere.where(_matches).toList();
    final searching = _query.isNotEmpty || _filtered;
    final present = caddies.where((p) => p.isAvailable).take(3).toList();
    final pending = ref.watch(pendingInteractionsProvider).valueOrNull ?? const <db.Interaction>[];

    final subtitle = [
      club?.clubName ?? 'Across Kenya',
      if (all.isNotEmpty) '${coachesHere == 1 ? '1 coach' : '$coachesHere coaches'}, ${caddiesHere == 1 ? '1 caddie' : '$caddiesHere caddies'}',
    ].join(' · ');

    return FoPage(
      actions: [FoRoundButton(LucideIcons.listFilter, _filtered ? 'Filters, on' : 'Filters', _showFilters, badge: _filtered)],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Caddies and coaches',
                  style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _SearchField(controller: _search, onChanged: (v) => setState(() => _query = v)),
        const SizedBox(height: 12),
        _RoleControl(
          selected: _role,
          onChanged: (r) {
            setState(() => _role = r);
            ref.read(marketplaceRoleFilterProvider.notifier).state = r;
          },
        ),
        if (_filtered) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_maxPrice != null) _token('Up to KES ${_kes.format(_maxPrice)}', () => setState(() => _maxPrice = null)),
              if (_minYears != null) _token('$_minYears+ years', () => setState(() => _minYears = null)),
              if (_personality != null) _token(_personality!, () => setState(() => _personality = null)),
              if (_course != null) _token(_course!, () => setState(() => _course = null)),
            ],
          ),
        ],
        if (pending.isNotEmpty && !searching) ...[
          const SizedBox(height: 24),
          const FoH2('Did you book them?'),
          _Card(
            children: [for (final i in pending) _InquiryRow(interaction: i, all: all)],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              'Tell us so your pros and history stay right.',
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ),
        ],
        if (present.isNotEmpty && !searching && club != null) ...[const SizedBox(height: 24), _HereNow(present)],
        if (async.isLoading && all.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CupertinoActivityIndicator()),
          )
        else if (async.hasError && all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: _Empty('Couldn’t load pros', 'Pull down or come back in a moment.', action: ('Try again', () => ref.invalidate(allProvidersProvider))),
          )
        else if (coaches.isEmpty && caddies.isEmpty && others.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: _Empty(
              all.isEmpty ? 'No pros here yet' : 'Nobody matches that',
              all.isEmpty ? 'Caddies and coaches show up as they join.' : 'Try another name or fewer filters.',
              action: _filtered ? ('Clear filters', _clear) : null,
            ),
          )
        else ...[
          if (coaches.isNotEmpty) ...[
            const SizedBox(height: 24),
            _SectionHead(icon: LucideIcons.graduationCap, colors: _coachTile, title: 'Coaches', trailing: coaches.any((p) => p.price != null) ? 'Per hour' : null),
            _Card(children: [for (final p in coaches) _ProRow(p)]),
          ],
          if (caddies.isNotEmpty) ...[
            const SizedBox(height: 24),
            _SectionHead(icon: LucideIcons.flagTriangleRight, colors: _caddieTile, title: 'Caddies', trailing: caddies.any((p) => p.price != null) ? 'Per round' : null),
            _Card(children: [for (final p in caddies) _ProRow(p)]),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: 24),
            FoH2(club == null ? 'Pros' : 'At other clubs'),
            _Card(children: [for (final p in others) _ProRow(p, showClub: true)]),
          ],
          if (here.isEmpty && club != null && others.isNotEmpty && !searching)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                'No caddies or coaches have listed ${club.clubName} yet.',
                style: Fo.t(13, color: Fo.sec, height: 18 / 13),
              ),
            ),
        ],
      ],
    );
  }

  void _clear() => setState(() {
    _maxPrice = null;
    _minYears = null;
    _personality = null;
    _course = null;
  });

  /// An active filter, with an x to remove it.
  Widget _token(String label, VoidCallback onRemove) => Semantics(
    button: true,
    label: 'Remove filter $label',
    excludeSemantics: true,
    child: GestureDetector(
      onTap: onRemove,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(999)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: Fo.t(15)),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: Fo.chev),
          ],
        ),
      ),
    ),
  );

  Future<T?> _pick<T>(String title, List<(T?, String)> options, T? current) => showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: Text(title),
      actions: [for (final (v, l) in options) CupertinoActionSheetAction(isDefaultAction: v == current, onPressed: () => Navigator.pop(ctx, v), child: Text(l))],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );

  /// Filters as a short settings list; each row opens its choices.
  void _showFilters() {
    final courses = {...(ref.read(coursesProvider).valueOrNull ?? const []).map((c) => c.name)}.toList()..sort();
    showObSheet<void>(
      context,
      (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          // Choices apply straight away, so the list behind the sheet updates.
          Future<void> choose<T>(String title, List<(T?, String)> options, T? current, void Function(T?) apply) async {
            final v = await _pick<Object>(title, [for (final (o, l) in options) (o ?? _any, l)], current ?? _any);
            if (v == null) return;
            setState(() => apply(v == _any ? null : v as T));
            setSheet(() {});
          }

          return ObSheet(
            title: 'Filters',
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ObGroup(
                  children: [
                    ObRow(
                      'Price',
                      value: _maxPrice == null ? 'Any' : 'Up to KES ${_kes.format(_maxPrice)}',
                      onTap: () => choose<double>('Most you’ll pay', [(null, 'Any price'), for (final p in _prices) (p, 'Up to KES ${_kes.format(p)}')], _maxPrice, (v) => _maxPrice = v),
                    ),
                    ObRow(
                      'Experience',
                      value: _minYears == null ? 'Any' : '$_minYears+ years',
                      onTap: () => choose<int>('Experience', const [(null, 'Any'), (2, '2+ years'), (3, '3+ years'), (5, '5+ years')], _minYears, (v) => _minYears = v),
                    ),
                    if (_role != 'coach')
                      ObRow(
                        'Caddie style',
                        value: _personality ?? 'Any',
                        onTap: () => choose<String>('Caddie style', [(null, 'Any'), for (final p in _personalities) (p, p)], _personality, (v) => _personality = v),
                      ),
                    ObRow(
                      'Knows the course',
                      value: _course ?? 'Any',
                      onTap: () => choose<String>('Knows the course', [(null, 'Any course'), for (final c in courses) (c, c)], _course, (v) => _course = v),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_filtered)
                  CupertinoButton(
                    onPressed: () {
                      _clear();
                      setSheet(() {});
                    },
                    child: Text('Clear filters', style: Ob.body(17, color: Ob.warn)),
                  ),
                ObButton(
                  height: 50,
                  radius: 14,
                  onPressed: () => Navigator.pop(sheet),
                  child: Text('Done', style: Ob.label(17)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static const _any = '__any__';
}

// ── Pieces ─────────────────────────────────────────────────────────────────

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(12)),
    child: Row(
      children: [
        Icon(LucideIcons.search, size: 18, color: Fo.sec),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            style: Fo.t(17),
            cursorColor: Fo.green,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: 'Name or speciality',
              hintStyle: Fo.t(17, color: Fo.sec),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: controller,
          builder: (_, _) => controller.text.isEmpty
              ? const SizedBox.shrink()
              : Semantics(
                  button: true,
                  label: 'Clear search',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () {
                      controller.clear();
                      onChanged('');
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: Fo.chev),
                    ),
                  ),
                ),
        ),
      ],
    ),
  );
}

class _RoleControl extends StatelessWidget {
  const _RoleControl({required this.selected, required this.onChanged});
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
    child: Row(
      children: [
        for (final (r, label) in const [('all', 'All'), ('caddie', 'Caddies'), ('coach', 'Coaches')])
          Expanded(
            child: Semantics(
              button: true,
              selected: r == selected,
              label: label,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (r == selected) return;
                  HapticFeedback.selectionClick();
                  onChanged(r);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: r == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                  child: Text(
                    label,
                    style: Fo.t(15, weight: r == selected ? FontWeight.w600 : FontWeight.w500, color: r == selected ? _segSelFg : null, height: 20 / 15),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.icon, required this.colors, required this.title, this.trailing});
  final IconData icon;
  final List<Color> colors;
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Row(
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(begin: const Alignment(-.4, -1), end: const Alignment(.4, 1), colors: colors),
          ),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2),
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: Fo.t(15, color: Fo.sec, height: 20 / 15),
          ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: ColoredBox(
      color: Ob.cardFill,
      child: Column(
        children: [for (final (i, c) in children.indexed) _Divided(last: i == children.length - 1, child: c)],
      ),
    ),
  );
}

/// A row with a hairline under it that starts after the avatar.
class _Divided extends StatelessWidget {
  const _Divided({required this.last, required this.child});
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (!last) Positioned(left: 74, right: 0, bottom: 0, child: Container(height: 0.5, color: Fo.sep)),
    ],
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.title, this.body, {this.action});
  final String title;
  final String body;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
    child: Column(
      children: [
        Icon(LucideIcons.users, size: 28, color: Fo.sec),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
        ),
        const SizedBox(height: 2),
        Text(
          body,
          textAlign: TextAlign.center,
          style: Fo.t(15, color: Fo.sec, height: 20 / 15),
        ),
        if (action != null) ...[
          const SizedBox(height: 10),
          CupertinoButton(
            onPressed: action!.$2,
            minimumSize: const Size(44, 44),
            child: Text(
              action!.$1,
              style: Fo.t(17, weight: FontWeight.w600, color: Fo.green),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Initials on a colour picked from the name, or the pro's photo.
class _Avatar extends ConsumerWidget {
  const _Avatar(this.p, {required this.size});
  final db.Provider p;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = p.userId.startsWith('demo-') ? p.avatarUrl : (ref.watch(specificUserProfileProvider(p.userId)).valueOrNull?.avatarUrl ?? p.avatarUrl);
    if (url != null && url.isNotEmpty) return ProfileImage(url: url, size: size, isCircle: true);
    final parts = p.name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final ini = parts.isEmpty ? '?' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    final color = _avatarColors[p.name.codeUnits.fold<int>(0, (a, c) => a + c) % _avatarColors.length];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Text(
          ini,
          style: Fo.t(size * .35, weight: FontWeight.w700, color: Colors.white),
        ),
      ),
    );
  }
}

/// Caddies who've signed in at the club today and not signed out.
class _HereNow extends StatelessWidget {
  const _HereNow(this.pros);
  final List<db.Provider> pros;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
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
                  'At the club now',
                  style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2),
                ),
              ),
            ),
            Text(
              DateFormat('EEE d MMM').format(DateTime.now()),
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ],
        ),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 3; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: i < pros.length ? _HereTile(pros[i]) : const SizedBox.shrink())],
        ],
      ),
    ],
  );
}

class _HereTile extends StatelessWidget {
  const _HereTile(this.p);
  final db.Provider p;

  @override
  Widget build(BuildContext context) {
    final coach = _isCoach(p);
    return Semantics(
      button: true,
      label: '${p.name}, ${coach ? 'coach' : 'caddie'}, at the club now. Book',
      excludeSemantics: true,
      child: FoPress(
        onTap: () => context.push('/marketplace/provider/${p.userId}'),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
          child: Column(
            children: [
              _Avatar(p, size: 54),
              const SizedBox(height: 8),
              Text(
                p.name.split(' ').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15),
              ),
              Text(
                coach ? 'Coach' : 'Caddie',
                style: Fo.t(12, weight: FontWeight.w600, color: coach ? _coachInk : Fo.green, height: 16 / 12),
              ),
              const SizedBox(height: 8),
              Container(
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(15)),
                child: Text(
                  'Book',
                  style: Fo.t(15, weight: FontWeight.w600, color: Fo.green),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A caddie or coach: who, what they're good at, and what they charge.
class _ProRow extends ConsumerWidget {
  const _ProRow(this.p, {this.showClub = false});
  final db.Provider p;
  final bool showClub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coach = _isCoach(p);
    // The same rating and count as their page: from the reviews it shows.
    // One batched query for the whole list, not a realtime stream per row.
    final reviews = ref.watch(listedProReviewsProvider.select((a) => a.valueOrNull?[p.userId])) ?? const <db.Review>[];
    final (:rating, :count) = ratingSummary(reviews, storedRating: p.rating, storedCount: p.totalReviews);
    final club = _list(p.coursesJson).firstOrNull ?? p.coachingLocation;
    // At other clubs: what they are and where. At yours: what they're good at.
    final line2 = showClub ? [coach ? 'Coach' : (_caddieLevel(p) ?? 'Caddie'), ?club].join(' · ') : (coach ? _specs(p) ?? 'Coach' : _caddieLevel(p) ?? 'Caddie');
    final bits = <InlineSpan>[];
    void add(InlineSpan s) {
      if (bits.isNotEmpty) bits.add(const TextSpan(text: ' · '));
      bits.add(s);
    }

    if (count > 0) {
      add(
        TextSpan(
          children: [
            TextSpan(
              text: '★ ',
              style: TextStyle(color: _star),
            ),
            TextSpan(text: rating.toStringAsFixed(1)),
          ],
        ),
      );
    }
    if (coach && p.experience > 0) add(TextSpan(text: '${p.experience} yrs'));
    if (!coach && (p.isAvailable || !showClub)) {
      add(TextSpan(text: p.isAvailable ? 'At the club now' : 'Not in today', style: TextStyle(color: p.isAvailable ? _gain : null)));
    }

    final price = p.price == null || p.price == 0 ? null : 'KES ${_kes.format(p.price)}';
    return Semantics(
      button: true,
      label: [
        p.name,
        if (line2.isNotEmpty) line2,
        if (count > 0) 'rated ${rating.toStringAsFixed(1)} from $count ${count == 1 ? 'review' : 'reviews'}',
        if (coach && p.experience > 0) '${p.experience} years',
        if (!coach) p.isAvailable ? 'at the club now' : 'not in today',
        if (price != null) '$price ${coach ? 'an hour' : 'a round'}',
      ].join(', '),
      excludeSemantics: true,
      child: FoPress(
        onTap: () => context.push('/marketplace/provider/${p.userId}'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                _Avatar(p, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                      ),
                      if (line2.isNotEmpty)
                        Text(
                          line2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                        ),
                      if (bits.isNotEmpty)
                        Text.rich(
                          TextSpan(children: bits),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                        ),
                    ],
                  ),
                ),
                if (price != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    price,
                    style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A pro the golfer called: did it turn into a booking?
class _InquiryRow extends ConsumerWidget {
  const _InquiryRow({required this.interaction, required this.all});
  final db.Interaction interaction;
  final List<db.Provider> all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = all.where((p) => p.userId == interaction.providerId).firstOrNull;
    if (provider == null) return const SizedBox.shrink();
    final service = ref.read(interactionServiceProvider);
    Widget answer(String label, Color color, VoidCallback onTap) => CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(44, 44),
      onPressed: onTap,
      child: Text(
        label,
        style: Fo.t(17, weight: FontWeight.w600, color: color),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      child: Row(
        children: [
          _Avatar(provider, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  provider.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                ),
                Text(
                  'You called ${_isCoach(provider) ? 'this coach' : 'this caddie'}',
                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                ),
              ],
            ),
          ),
          answer('No', Fo.sec, () => service.ignoreInteraction(interaction.id)),
          answer('Yes', Fo.green, () => service.confirmBooking(interaction.id, true)),
        ],
      ),
    );
  }
}
