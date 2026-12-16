import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/app_config.dart';
import '../../core/providers/restaurant_provider.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';
import '../onboarding/ob_widgets.dart';

/// The times a table can be booked for, lunch then dinner.
const reservationTimeSlots = ['12:00', '12:30', '13:00', '13:30', '18:00', '18:30', '19:00', '19:30', '20:00'];

const _mine = Color(0xFFE46F00);
const _sel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _selFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));
const _plan = ObColor(Color(0xFFF6F3EC), Color(0xFF141416));
const _tbl = ObColor(Color(0xFFFFFFFF), Color(0xFF3A3A3C));
const _tblEdge = ObColor(Color(0xFF3C3C43), Color(0xFF8E8E93));
const _taken = ObColor(Color(0xFFDEDAD0), Color(0xFF2C2C2E));
const _chair = Color(0xFF8E8E93);
const _barBg = ObColor(Color(0xF0F9F9FB), Color(0xEB121214));

/// Pick a day, time, area and table on a plan of the room, then book.
class TableReservationScreen extends ConsumerStatefulWidget {
  final String clubId;
  final RestaurantLocation location;

  const TableReservationScreen({super.key, required this.clubId, required this.location, this.initialDate, this.initialTime, this.clubName});

  /// The day and time picked before opening, e.g. on the Clubhouse card.
  final DateTime? initialDate;
  final String? initialTime;
  final String? clubName;

  @override
  ConsumerState<TableReservationScreen> createState() => _TableReservationScreenState();
}

class _TableReservationScreenState extends ConsumerState<TableReservationScreen> {
  late DateTime _date = DateUtils.dateOnly(widget.initialDate ?? DateTime.now());
  late String _time = reservationTimeSlots.contains(widget.initialTime) ? widget.initialTime! : reservationTimeSlots.first;
  late RestaurantLocation _area = widget.location;
  String? _tableId;
  int _party = 2;
  bool _booking = false;
  final _timeKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _time = _firstOpen(_date, prefer: _time) ?? _time;
    _revealTime();
  }

  /// Scrolls the chosen time into view in its row.
  void _revealTime() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _timeKey.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5, duration: const Duration(milliseconds: 250));
      });

  static DateTime _at(DateTime day, String hm) => DateTime(day.year, day.month, day.day, int.parse(hm.split(':')[0]), int.parse(hm.split(':')[1]));

  /// Too soon to book: leave half an hour to get there.
  static bool _past(DateTime day, String hm) => !_at(day, hm).isAfter(DateTime.now().add(const Duration(minutes: 30)));

  /// [prefer] if it's still bookable on [day], else the first time that is.
  static String? _firstOpen(DateTime day, {String? prefer}) {
    if (prefer != null && !_past(day, prefer)) return prefer;
    return reservationTimeSlots.where((t) => !_past(day, t)).firstOrNull;
  }

  Set<String> _bookedAt(String time) =>
      ref.watch(bookedTableIdsProvider(ReservationSlotParams(locationId: _area.id, date: _date, time: time))).valueOrNull ?? const <String>{};

  @override
  Widget build(BuildContext context) {
    final areas = ref.watch(restaurantLocationsProvider(widget.clubId)).valueOrNull ?? [widget.location];
    final tablesAsync = ref.watch(restaurantTablesProvider(_area.id));
    final tables = tablesAsync.valueOrNull ?? const <RestaurantTable>[];
    final booked = _bookedAt(_time);
    final picked = tables.where((t) => t.id == _tableId).firstOrNull;
    final today = DateUtils.dateOnly(DateTime.now());
    final open = reservationTimeSlots.where((t) => !_past(_date, t)).toList();
    final dayOpen = open.isNotEmpty;
    final biggest = tables.fold<int>(0, (m, t) => t.seatCount > m ? t.seatCount : m);

    return FoPage(
      actions: [_guests()],
      bottom: _bottomBar(picked),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('Book a table', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            Text([widget.clubName, 'Clubhouse'].whereType<String>().join(' · '), style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 22),
        // Days
        Row(children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _day(today.add(Duration(days: i)), i == 0)),
          ],
        ]),
        const SizedBox(height: 10),
        // Times
        if (dayOpen) SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            // Times already gone today aren't offered at all.
            itemCount: open.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final t = open[i];
              final taken = _bookedAt(t);
              final full = tables.isNotEmpty && !tables.any((x) => x.seatCount >= _party && !taken.contains(x.id));
              return _timeChip(t, on: t == _time, off: full, why: full ? 'fully booked' : null);
            },
          ),
        ),
        const SizedBox(height: 22),
        // Plan
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (areas.length > 1) ...[_areas(areas), const SizedBox(height: 12)],
            Container(
              constraints: const BoxConstraints(minHeight: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 22),
              decoration: BoxDecoration(color: _plan, borderRadius: BorderRadius.circular(16)),
              alignment: Alignment.center,
              child: tablesAsync.isLoading && tables.isEmpty
                  ? const CupertinoActivityIndicator()
                  : tables.isEmpty
                      ? Text('No tables set up in ${_area.name} yet.', textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec))
                      : !dayOpen
                          ? Text('Booking has closed for today. Pick another day.', textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec))
                          : Wrap(
                              spacing: 18,
                              runSpacing: 20,
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [for (final t in tables) _table(t, booked.contains(t.id), t.seatCount < _party)],
                            ),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 16, runSpacing: 6, children: [
              _legend(_tbl, 'Free', edge: _tblEdge),
              _legend(_taken, 'Booked or too small'),
              _legend(_mine, 'Your table'),
            ]),
            if (tables.isNotEmpty && _party > biggest) ...[
              const SizedBox(height: 10),
              Text('No single table in ${_area.name} seats $_party. Try another area or call the clubhouse.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ],
          ]),
        ),
        if (picked != null) ...[
          const SizedBox(height: 22),
          FoList([
            FoRow('Table ${picked.tableNumber} · ${_area.name}',
                tone: FoTone.orange, icon: LucideIcons.armchair, subtitle: 'Seats ${picked.seatCount}', trailing: const SizedBox.shrink()),
            FoRow('${_when(_date, _time)} at $_time',
                tone: FoTone.teal, icon: LucideIcons.clock, subtitle: 'For $_party ${_party == 1 ? 'guest' : 'guests'}', trailing: const SizedBox.shrink()),
          ]),
        ],
      ],
    );
  }

  static String _when(DateTime day, String time) {
    if (DateUtils.isSameDay(day, DateTime.now())) return int.parse(time.split(':')[0]) >= 17 ? 'Tonight' : 'Today';
    if (DateUtils.isSameDay(day, DateTime.now().add(const Duration(days: 1)))) return 'Tomorrow';
    return DateFormat('EEEE d MMM').format(day);
  }

  Widget _guests() {
    Widget step(String sign, String label, VoidCallback? onTap) => Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap();
                  },
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
              child: Text(sign, style: Fo.t(20, weight: FontWeight.w500, height: 1, color: onTap == null ? Fo.sec : null)),
            ),
          ),
        );
    void set(int n) => setState(() {
          _party = n;
          final tables = ref.read(restaurantTablesProvider(_area.id)).valueOrNull ?? const <RestaurantTable>[];
          if (tables.any((t) => t.id == _tableId && t.seatCount < n)) _tableId = null;
        });
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        step('−', 'Fewer guests', _party > 1 ? () => set(_party - 1) : null),
        SizedBox(
          width: 76,
          child: Text('$_party ${_party == 1 ? 'guest' : 'guests'}', textAlign: TextAlign.center, style: Fo.t(15, weight: FontWeight.w600)),
        ),
        step('+', 'More guests', _party < 20 ? () => set(_party + 1) : null),
      ]),
    );
  }

  Widget _day(DateTime d, bool first) {
    final on = DateUtils.isSameDay(d, _date);
    final fg = on ? _selFg : Ob.cream;
    return Semantics(
      button: true,
      selected: on,
      label: first ? 'Today' : DateFormat('EEEE d MMMM').format(d),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => setState(() {
          _date = d;
          _tableId = null;
          _time = _firstOpen(d, prefer: _time) ?? _time;
          _revealTime();
        }),
        child: Container(
          height: 58,
          decoration: BoxDecoration(color: on ? _sel : Ob.cardFill, borderRadius: BorderRadius.circular(16)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(first ? 'Today' : DateFormat('EEE').format(d), style: Fo.t(12, weight: FontWeight.w600, height: 15 / 12, color: fg.withValues(alpha: .8))),
            const SizedBox(height: 1),
            Text('${d.day}', style: Fo.t(20, weight: FontWeight.w700, height: 24 / 20, color: fg)),
          ]),
        ),
      ),
    );
  }

  Widget _timeChip(String t, {required bool on, required bool off, String? why}) => Semantics(
        button: true,
        selected: on,
        enabled: !off,
        label: why == null ? t : '$t, $why',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: off
              ? null
              : () => setState(() {
                    _time = t;
                    _tableId = null;
                  }),
          child: Container(
            key: on ? _timeKey : null,
            width: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? _mine : Ob.cardFill, borderRadius: BorderRadius.circular(18)),
            child: Text(
              t,
              style: Fo.t(15, weight: FontWeight.w600, color: on ? Colors.white : (off ? Fo.sec : null)).copyWith(
                decoration: off ? TextDecoration.lineThrough : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      );

  Widget _areas(List<RestaurantLocation> areas) => Container(
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          for (final a in areas)
            Expanded(
              child: Semantics(
                button: true,
                selected: a.id == _area.id,
                label: a.name,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => setState(() {
                    _area = a;
                    _tableId = null;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: a.id == _area.id ? _sel : Colors.transparent, borderRadius: BorderRadius.circular(15)),
                    child: Text(a.name,
                        style: Fo.t(15, weight: a.id == _area.id ? FontWeight.w600 : FontWeight.w500, height: 20 / 15, color: a.id == _area.id ? _selFg : null)),
                  ),
                ),
              ),
            ),
        ]),
      );

  /// One table with its chairs: two either side, more split top and bottom.
  Widget _table(RestaurantTable t, bool booked, bool small) {
    final on = t.id == _tableId;
    final off = booked || small;
    final round = t.shape == 'round';
    final n = t.seatCount;
    final (w, h) = round
        ? switch (n) { <= 2 => (30.0, 30.0), <= 4 => (38.0, 38.0), _ => (44.0, 44.0) }
        : switch (n) { <= 2 => (30.0, 30.0), <= 4 => (60.0, 34.0), _ => (14.0 * n, 34.0) };
    const c = 12.0, gap = 3.0;
    final sides = n <= 2;
    final top = sides ? 0 : n ~/ 2, bottom = sides ? 0 : n - n ~/ 2;
    final cellW = sides ? w + 2 * (c + gap) : w;
    final cellH = sides ? h : h + 2 * (c + gap);
    final chairColor = on ? _mine : (off ? _taken : _chair);

    Widget chair(double left, double topY) => Positioned(
          left: left,
          top: topY,
          child: Container(width: c, height: c, decoration: BoxDecoration(color: chairColor, borderRadius: BorderRadius.circular(4))),
        );
    List<Widget> row(int count, double y) => [
          for (var i = 0; i < count; i++) chair((w / count) * (i + .5) - c / 2, y),
        ];

    return Semantics(
      button: true,
      selected: on,
      enabled: !off,
      label: 'Table ${t.tableNumber}, ${t.seatCount} seats${booked ? ', booked' : (small ? ', too small' : '')}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: off
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _tableId = on ? null : t.id);
              },
        child: SizedBox(
          width: cellW,
          height: cellH,
          child: Stack(clipBehavior: Clip.none, children: [
            if (sides) ...[chair(0, (h - c) / 2), chair(cellW - c, (h - c) / 2)],
            if (!sides) ...[...row(top, 0), ...row(bottom, cellH - c)],
            Positioned(
              left: sides ? c + gap : 0,
              top: sides ? 0 : c + gap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: w,
                height: h,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? _mine : (off ? _taken : _tbl),
                  borderRadius: BorderRadius.circular(round ? w / 2 : 10),
                  border: Border.all(color: on ? _mine : (off ? Colors.transparent : _tblEdge), width: 1.5),
                  boxShadow: on ? [BoxShadow(color: _mine.withValues(alpha: .25), spreadRadius: 4)] : null,
                ),
                child: Text(t.tableNumber, style: Fo.t(13, weight: FontWeight.w700, color: on ? Colors.white : (off ? Fo.sec : null))),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _legend(Color c, String label, {Color? edge}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4), border: edge == null ? null : Border.all(color: edge, width: 1.5)),
        ),
        const SizedBox(width: 6),
        Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ]);

  Widget _bottomBar(RestaurantTable? picked) => Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: _barBg, border: Border(top: BorderSide(color: Fo.sep, width: .5))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FoPill(
            label: _booking
                ? 'Booking…'
                : picked == null
                    ? 'Pick a table'
                    : 'Book table ${picked.tableNumber} · $_time · $_party ${_party == 1 ? 'guest' : 'guests'}',
            background: picked == null ? Fo.fill : _mine,
            foreground: picked == null ? Fo.sec : Colors.white,
            onTap: picked == null || _booking ? null : _book,
          ),
          const SizedBox(height: 8),
          Text('The clubhouse sees your name and how many are coming.', textAlign: TextAlign.center, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]),
      );

  Future<void> _book() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    final tableId = _tableId;
    if (userId == null || tableId == null) return;
    if (_past(_date, _time)) {
      TopNotification.showError(context, 'That time has passed. Pick a later one.');
      return;
    }
    setState(() => _booking = true);
    try {
      final dateStr = DateFormat('yyyy-MM-dd').format(_date);
      // DEMO_MODE: demo tables aren't on the server, so the booking stays here.
      if (!(AppConfig.demoMode && _area.id.startsWith('demo-'))) {
        await Supabase.instance.client.from('club_restaurant_reservations').insert({
          'table_id': tableId,
          'club_id': widget.clubId,
          'player_id': userId,
          'party_size': _party,
          'reservation_date': dateStr,
          'reservation_time': '$_time:00',
        });
      }
      ref.invalidate(bookedTableIdsProvider);
      if (!mounted) return;
      final table = (ref.read(restaurantTablesProvider(_area.id)).valueOrNull ?? const <RestaurantTable>[]).where((t) => t.id == tableId).firstOrNull;
      await Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ReservationConfirmedDialog(
          locationName: _area.name,
          tableNumber: table?.tableNumber ?? '',
          date: _date,
          time: _time,
          partySize: _party,
        ),
      ));
      if (mounted) Navigator.of(context).pop();
    } on PostgrestException catch (e) {
      debugPrint('Book table: $e');
      if (mounted) {
        TopNotification.showError(context, e.message.contains('duplicate') ? 'Someone just booked that table. Pick another.' : 'Couldn’t book the table. Try again.');
      }
    } catch (e) {
      debugPrint('Book table: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t book the table. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }
}

/// Shown after a table is booked.
class ReservationConfirmedDialog extends StatelessWidget {
  final String locationName;
  final String tableNumber;
  final DateTime date;
  final String time;
  final int partySize;

  const ReservationConfirmedDialog({
    super.key,
    required this.locationName,
    required this.tableNumber,
    required this.date,
    required this.time,
    required this.partySize,
  });

  @override
  Widget build(BuildContext context) {
    final when = _TableReservationScreenState._when(date, time);
    return Scaffold(
      backgroundColor: Ob.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            const Spacer(),
            Image.asset(ObBot.ball.happy, width: 150, height: 150),
            const SizedBox(height: 12),
            Text('Table booked', style: Fo.t(15, weight: FontWeight.w600, color: _mine)),
            const SizedBox(height: 6),
            Text('$when at $time', textAlign: TextAlign.center, style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4)),
            const SizedBox(height: 10),
            Text(
              'Table $tableNumber · $locationName · $partySize ${partySize == 1 ? 'guest' : 'guests'}. The clubhouse has your name.',
              textAlign: TextAlign.center,
              style: Fo.t(17, color: Fo.sec, height: 22 / 17),
            ),
            const Spacer(),
            FoPill(label: 'Done', background: _sel, foreground: _selFg, height: 52, onTap: () => Navigator.of(context).pop()),
            const SizedBox(height: 16),
          ]),
        ),
      ),
    );
  }
}
