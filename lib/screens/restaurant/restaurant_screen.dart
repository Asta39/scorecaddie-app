import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers/club_feed_provider.dart';
import '../../core/providers/restaurant_provider.dart';
import '../../core/services/pdf_cache_service.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import '../social/components/feed_tab.dart' show ClubNote;
import 'menu_pdf_viewer_screen.dart';
import 'table_reservation_screen.dart';

const _bookTop = Color(0xFFFFAA33);
const _bookBottom = Color(0xFFE46F00);
const _bookInk = Color(0xFFC25E00);
const _orangeText = ObColor(Color(0xFFB25000), Color(0xFFFF9F0A));
const _blueText = ObColor(Color(0xFF0062CC), Color(0xFF409CFF));
const _pdfBg = ObColor(Color(0xFFEDE6D8), Color(0xFF2C2A26));
const _pdfTag = ObColor(Color(0xFFD42A48), Color(0xFFE5304F));
const _dot = ObColor(Color(0xFFC7C7CC), Color(0xFF48484A));
const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

final _kes = NumberFormat('#,###');

const _order = ['starter', 'main', 'special', 'dessert', 'drink'];
String _course(String c) => switch (c) {
      'starter' => 'Starters',
      'main' => 'Mains',
      'special' => 'Specials',
      'dessert' => 'Desserts',
      'drink' => 'Drinks',
      _ => c.isEmpty ? 'Other' : c[0].toUpperCase() + c.substring(1),
    };

/// The clubhouse: book a table for the next meal, what's new from the
/// kitchen (and the full PDF menus), then the menu by course.
class RestaurantScreen extends ConsumerStatefulWidget {
  const RestaurantScreen({super.key});

  @override
  ConsumerState<RestaurantScreen> createState() => _RestaurantScreenState();
}

class _RestaurantScreenState extends ConsumerState<RestaurantScreen> {
  String? _course;

  @override
  Widget build(BuildContext context) {
    final club = ref.watch(activeClubProvider);
    final memberships = ref.watch(userClubMembershipsProvider);
    final phone = club == null ? null : ref.watch(clubPhoneProvider(club.clubId)).valueOrNull;

    final items = club == null ? const <MenuItem>[] : ref.watch(clubMenuProvider(club.clubId)).valueOrNull ?? const <MenuItem>[];
    final menuAsync = club == null ? null : ref.watch(clubMenuProvider(club.clubId));
    final docs = club == null ? const <MenuDocument>[] : ref.watch(clubMenuDocumentsProvider(club.clubId)).valueOrNull ?? const <MenuDocument>[];
    final courses = [..._order.where((c) => items.any((i) => i.category == c)), ...{for (final i in items) if (!_order.contains(i.category)) i.category}];
    final course = courses.contains(_course) ? _course! : (courses.contains('main') ? 'main' : courses.firstOrNull);
    final picks = [...items.where((i) => i.category == 'special'), ...items.where((i) => i.isNew && i.category != 'special')];

    return FoPage(
      onRefresh: () async {
        if (club == null) return;
        ref.invalidate(clubMenuProvider(club.clubId));
        ref.invalidate(clubMenuDocumentsProvider(club.clubId));
        ref.invalidate(restaurantLocationsProvider(club.clubId));
      },
      actions: [
        if (phone != null) FoRoundButton(LucideIcons.phone, 'Call the clubhouse', () => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), '')))),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('Clubhouse', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            if (club != null) ...[
              const SizedBox(height: 4),
              Text(club.clubName, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ],
          ]),
        ),
        const SizedBox(height: 28),
        if (club == null)
          memberships.isLoading
              ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
              : const ClubNote(icon: LucideIcons.utensils, title: 'No club yet', body: 'Join your club to see its menu and book a table.')
        else ...[
          _BookCard(clubId: club.clubId, clubName: club.clubName),
          if (picks.isNotEmpty || docs.isNotEmpty) ...[
            const SizedBox(height: 28),
            const FoH2('From the kitchen'),
            _Kitchen(picks: picks, docs: docs),
          ],
          const SizedBox(height: 28),
          const FoH2('Menu'),
          if ((menuAsync?.isLoading ?? false) && items.isEmpty)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CupertinoActivityIndicator()))
          else if (items.isEmpty)
            ClubNote(
              icon: LucideIcons.utensils,
              title: 'No menu here yet',
              body: docs.isEmpty ? 'The kitchen hasn’t put its menu up yet.' : 'The kitchen’s menus are above as PDFs.',
            )
          else ...[
            if (courses.length > 1) ...[
              _CourseControl(courses: courses, selected: course!, onChanged: (c) => setState(() => _course = c)),
              const SizedBox(height: 12),
            ],
            _MenuList(items.where((i) => i.category == course).toList()),
          ],
        ],
      ],
    );
  }
}

// ── Book a table ───────────────────────────────────────────────────────────

/// The next meal you can still book: lunch until 13:30, then dinner, then
/// tomorrow's lunch. Returns the day, a label and its open times.
(DateTime, String, List<String>) _nextMeal(DateTime now) {
  DateTime at(DateTime day, String hm) => DateTime(day.year, day.month, day.day, int.parse(hm.split(':')[0]), int.parse(hm.split(':')[1]));
  final today = DateUtils.dateOnly(now);
  // Leave half an hour to get there.
  final soon = now.add(const Duration(minutes: 30));
  final lunch = reservationTimeSlots.where((t) => int.parse(t.split(':')[0]) < 15).toList();
  final dinner = reservationTimeSlots.where((t) => int.parse(t.split(':')[0]) >= 15).toList();
  final lunchLeft = lunch.where((t) => at(today, t).isAfter(soon)).toList();
  if (lunchLeft.isNotEmpty) return (today, 'Lunch today', lunchLeft);
  final dinnerLeft = dinner.where((t) => at(today, t).isAfter(soon)).toList();
  if (dinnerLeft.isNotEmpty) return (today, 'Dinner tonight', dinnerLeft);
  return (today.add(const Duration(days: 1)), 'Lunch tomorrow', lunch);
}

class _BookCard extends ConsumerStatefulWidget {
  const _BookCard({required this.clubId, this.clubName});
  final String clubId;
  final String? clubName;

  @override
  ConsumerState<_BookCard> createState() => _BookCardState();
}

class _BookCardState extends ConsumerState<_BookCard> {
  String? _locationId;
  String? _time;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(restaurantLocationsProvider(widget.clubId));
    final locations = async.valueOrNull ?? const <RestaurantLocation>[];
    if (async.isLoading && locations.isEmpty) return const SizedBox(height: 120, child: Center(child: CupertinoActivityIndicator()));
    if (locations.isEmpty) {
      return const ClubNote(icon: LucideIcons.utensils, title: 'No table booking here', body: 'The club hasn’t opened table booking in the app yet.');
    }

    final loc = locations.where((l) => l.id == _locationId).firstOrNull ?? locations.first;
    final (day, meal, slots) = _nextMeal(DateTime.now());
    final shown = slots.take(4).toList();
    final time = shown.contains(_time) ? _time! : shown.first;
    final tables = ref.watch(restaurantTablesProvider(loc.id)).valueOrNull;
    final booked = ref.watch(bookedTableIdsProvider(ReservationSlotParams(locationId: loc.id, date: day, time: time))).valueOrNull;
    final free = tables == null || booked == null ? null : tables.where((t) => !booked.contains(t.id)).length;
    final eyebrow = [
      if (locations.length == 1) loc.name,
      if (free != null && tables!.isNotEmpty) free == 0 ? 'Fully booked at $time' : '$free of ${tables.length} tables free at $time',
    ].join(' · ');

    const white = Colors.white;
    return Semantics(
      container: true,
      label: 'Book a table. $meal',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(begin: Alignment(-.6, -1), end: Alignment(.6, 1), colors: [_bookTop, _bookBottom]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: white.withValues(alpha: .22), borderRadius: BorderRadius.circular(14)),
              child: const Icon(LucideIcons.utensils, size: 22, color: white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (eyebrow.isNotEmpty) Text(eyebrow, style: Fo.t(13, weight: FontWeight.w600, color: white.withValues(alpha: .88), height: 18 / 13)),
                const SizedBox(height: 1),
                Text(meal, style: Fo.t(22, weight: FontWeight.w700, color: white, height: 27 / 22, spacing: -0.2)),
              ]),
            ),
          ]),
          if (locations.length > 1) ...[
            const SizedBox(height: 14),
            _pills([for (final l in locations) (l.id, l.name)], loc.id, (id) => setState(() => _locationId = id), 'Where'),
          ],
          const SizedBox(height: 10),
          _pills([for (final t in shown) (t, t)], time, (t) => setState(() => _time = t), 'Time'),
          const SizedBox(height: 14),
          FoPress(
            label: 'Choose your table',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => TableReservationScreen(clubId: widget.clubId, location: loc, initialDate: day, initialTime: time, clubName: widget.clubName),
            )),
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(24)),
              child: Text('Choose your table', style: Fo.t(17, weight: FontWeight.w600, color: _bookInk)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _pills(List<(String, String)> options, String selected, ValueChanged<String> onTap, String group) => Semantics(
        label: group,
        child: Row(children: [
          for (final (i, (id, label)) in options.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                selected: id == selected,
                child: FoPress(
                  label: label,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onTap(id);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: id == selected ? Colors.white : Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(18)),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Fo.t(15, weight: FontWeight.w600, color: id == selected ? _bookInk : Colors.white).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      );
}

// ── From the kitchen ───────────────────────────────────────────────────────

class _Kitchen extends StatefulWidget {
  const _Kitchen({required this.picks, required this.docs});
  final List<MenuItem> picks;
  final List<MenuDocument> docs;

  @override
  State<_Kitchen> createState() => _KitchenState();
}

class _KitchenState extends State<_Kitchen> {
  final _controller = ScrollController();
  int _page = 0;

  static const _w = 264.0;
  static const _gap = 10.0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final p = (_controller.offset / (_w + _gap)).round();
      if (p != _page) setState(() => _page = p);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      for (final m in widget.picks) _PickCard(m),
      for (final d in widget.docs) _MenuDocCard(d),
    ];
    final count = cards.length;
    return Column(children: [
      SizedBox(
        height: 286,
        child: ListView.separated(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          physics: const _SnapPhysics(extent: _w + _gap),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (_, i) => SizedBox(width: count == 1 ? MediaQuery.sizeOf(context).width - 32 : _w, child: cards[i]),
        ),
      ),
      if (count > 1) ...[
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 7),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == _page.clamp(0, count - 1) ? 18 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == _page.clamp(0, count - 1) ? Ob.cream : _dot, borderRadius: BorderRadius.circular(4)),
              ),
            ],
          ]),
        ),
      ],
    ]);
  }
}

/// Settles on a card edge after a fling.
class _SnapPhysics extends ScrollPhysics {
  const _SnapPhysics({required this.extent, super.parent});
  final double extent;

  @override
  _SnapPhysics applyTo(ScrollPhysics? ancestor) => _SnapPhysics(extent: extent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) || (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final page = position.pixels / extent + (velocity.abs() > 300 ? velocity.sign * .5 : 0);
    final target = (page.round() * extent).clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < .5) return null;
    return ScrollSpringSimulation(spring, position.pixels, target, velocity, tolerance: toleranceFor(position));
  }

  @override
  bool get allowImplicitScrolling => false;
}

Widget _cardShell({required Widget top, required String eyebrow, required Color eyebrowColor, required String title, String? sub, required Widget foot}) => ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 168, child: top),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(eyebrow, style: Fo.t(12, weight: FontWeight.w700, color: eyebrowColor, height: 16 / 12, spacing: .3)),
                const SizedBox(height: 3),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20, spacing: -0.2)),
                if (sub != null) ...[
                  const SizedBox(height: 3),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ],
                const Spacer(),
                foot,
              ]),
            ),
          ),
        ]),
      ),
    );

class _PickCard extends StatelessWidget {
  const _PickCard(this.m);
  final MenuItem m;

  @override
  Widget build(BuildContext context) {
    final photo = m.photoUrl ?? '';
    final special = m.category == 'special';
    final added = m.createdAt == null
        ? null
        : DateUtils.isSameDay(m.createdAt, DateTime.now())
            ? 'Added today'
            : 'Added ${DateFormat('d MMM').format(m.createdAt!)}';
    return Semantics(
      container: true,
      label: '${special ? 'Chef’s pick' : 'New'}: ${m.name}${m.priceKes == null ? '' : ', KES ${_kes.format(m.priceKes)}'}. ${m.description ?? ''}',
      excludeSemantics: true,
      child: _cardShell(
        top: photo.isEmpty
            ? ColoredBox(color: Fo.tint, child: Center(child: Icon(LucideIcons.chefHat, size: 40, color: Fo.green)))
            : photo.startsWith('assets/')
                ? Image.asset(photo, fit: BoxFit.cover)
                : Image.network(photo, fit: BoxFit.cover, errorBuilder: (_, _, _) => ColoredBox(color: Fo.tint)),
        eyebrow: special ? 'CHEF’S PICK' : 'NEW',
        eyebrowColor: _orangeText,
        title: m.name,
        sub: m.description,
        foot: Row(children: [
          if (m.priceKes != null) Text('KES ${_kes.format(m.priceKes)}', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          const Spacer(),
          if (added != null) Text(added, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]),
      ),
    );
  }
}

/// A full menu the club uploaded as a PDF: its first page as a cover.
class _MenuDocCard extends StatefulWidget {
  const _MenuDocCard(this.doc);
  final MenuDocument doc;

  @override
  State<_MenuDocCard> createState() => _MenuDocCardState();
}

class _MenuDocCardState extends State<_MenuDocCard> {
  File? _cover;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    PdfCacheService.getCachedThumbnail(widget.doc.pdfUrl).then((f) {
      if (mounted) setState(() => _cover = f);
    }, onError: (_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  void _open() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MenuPdfViewerScreen(title: widget.doc.name, pdfUrl: widget.doc.pdfUrl)));

  @override
  Widget build(BuildContext context) {
    final page = Container(
      width: 104,
      height: 140,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFFBF7EE),
        borderRadius: BorderRadius.circular(3),
        boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: _cover != null
          ? Image.file(_cover!, fit: BoxFit.cover, alignment: Alignment.topCenter)
          : Center(child: _failed ? const Icon(LucideIcons.fileText, size: 28, color: Color(0xFF8A8478)) : const CupertinoActivityIndicator()),
    );
    return Semantics(
      button: true,
      label: 'Open the ${widget.doc.name} menu, PDF',
      excludeSemantics: true,
      child: FoPress(
        onTap: _open,
        child: _cardShell(
          top: ColoredBox(
            color: _pdfBg,
            child: Stack(children: [
              Positioned(
                left: 36,
                top: 20,
                child: Transform.rotate(
                  angle: .07,
                  child: Container(width: 104, height: 140, decoration: BoxDecoration(color: const Color(0xFFEFE8DA), borderRadius: BorderRadius.circular(3), boxShadow: const [BoxShadow(color: Color(0x24000000), blurRadius: 16, offset: Offset(0, 6))])),
                ),
              ),
              Positioned(left: 26, top: 14, child: page),
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _pdfTag, borderRadius: BorderRadius.circular(12)),
                  child: Text('PDF', style: Fo.t(12, weight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            ]),
          ),
          eyebrow: 'MENU',
          eyebrowColor: _blueText,
          title: widget.doc.name.trim(),
          foot: Row(children: [
            Text('The full menu', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            const Spacer(),
            Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(15)),
              child: Text('Open', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── Menu ───────────────────────────────────────────────────────────────────

class _CourseControl extends StatelessWidget {
  const _CourseControl({required this.courses, required this.selected, required this.onChanged});
  final List<String> courses;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          for (final c in courses)
            Expanded(
              child: Semantics(
                button: true,
                selected: c == selected,
                label: _course(c),
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (c == selected) return;
                    HapticFeedback.selectionClick();
                    onChanged(c);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(_course(c), style: Fo.t(courses.length > 4 ? 14 : 15, weight: c == selected ? FontWeight.w600 : FontWeight.w500, color: c == selected ? _segSelFg : null)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class _MenuList extends StatelessWidget {
  const _MenuList(this.items);
  final List<MenuItem> items;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, m) in items.indexed)
              Semantics(
                label: '${m.name}${m.isNew ? ', new' : ''}${m.priceKes == null ? '' : ', KES ${_kes.format(m.priceKes)}'}. ${m.description ?? ''}',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(0, 13, 16, 13),
                    decoration: BoxDecoration(border: i == items.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep, width: 0.5))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Flexible(child: Text(m.name, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
                            if (m.isNew) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(6)),
                                child: Text('New', style: Fo.t(12, weight: FontWeight.w600, color: Fo.green)),
                              ),
                            ],
                          ]),
                          if ((m.description ?? '').isNotEmpty) ...[
                            const SizedBox(height: 1),
                            Text(m.description!, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                          ],
                        ]),
                      ),
                      const SizedBox(width: 12),
                      if (m.priceKes != null) Text('KES ${_kes.format(m.priceKes)}', style: Fo.t(17, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
}
