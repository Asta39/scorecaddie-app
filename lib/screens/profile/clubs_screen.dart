import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:drift/drift.dart' as drift;
import '../onboarding/ob_app.dart';
import '../onboarding/ob_forms.dart';
import '../onboarding/ob_style.dart';
import '../marketplace/session_row.dart' show FoRowsCard;
import '../../providers/app_providers.dart';
import '../../core/database/database.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';

/// The four kinds of club, each with its colour: a soft tint behind the
/// club's code and a gradient for its section and gapping bar.
enum _Kind {
  wood(Fo.green, ObColor(Color(0x1C2E7D1F), Color(0x2E6BBF3A)), FoTone.green),
  iron(Fo.blue, ObColor(Color(0x1A0062CC), Color(0x2E409CFF)), FoTone.blue),
  wedge(Fo.orange, ObColor(Color(0x1FE46F00), Color(0x2EFF9F0A)), FoTone.orange),
  putt(ObColor(Color(0xFF5856D6), Color(0xFF8E8CF5)), ObColor(Color(0x1C5856D6), Color(0x338E8CF5)), FoTone.indigo);

  const _Kind(this.fg, this.tint, this.tone);
  final Color fg;
  final Color tint;
  final FoTone tone;

  static _Kind of(String type) {
    final t = type.toLowerCase();
    if (t.contains('putter')) return putt;
    if (t.contains('driver') || t.contains('wood') || t.contains('hybrid') || t.contains('rescue')) return wood;
    if (t.contains('pitching') || t.contains('iron')) return iron;
    return wedge;
  }
}

/// The filter at the top.
enum _Show { all, woods, irons, wedges }

const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));
const _warnTint = ObColor(Color(0x1FE46F00), Color(0x2EFF9F0A));

/// A gap this big (in yards) between two clubs next to each other leaves
/// distances you have no full swing for.
const _bigGap = 18.0;

/// The player's bag: the clubs (up to 14 count) with their carries and the
/// gaps between them, then accessories.
class ClubsScreen extends ConsumerStatefulWidget {
  const ClubsScreen({super.key});

  static const _standardSet = ['Driver', '3 wood', '5 hybrid', '5 iron', '6 iron', '7 iron', '8 iron', '9 iron', 'Pitching wedge', 'Sand wedge', 'Putter'];

  static String short(String type) {
    final t = type.toLowerCase();
    if (t.contains('driver')) return 'Dr';
    if (t.contains('putter')) return 'Pt';
    if (t.contains('pitching')) return 'PW';
    if (t.contains('sand')) return 'SW';
    if (t.contains('gap')) return 'GW';
    if (t.contains('lob')) return 'LW';
    final n = RegExp(r'\d+').firstMatch(t)?.group(0);
    if (n != null && t.contains('wood')) return '${n}W';
    if (n != null && t.contains('hybrid')) return '${n}H';
    if (n != null && (t.contains('iron') || t.contains('i'))) return '${n}i';
    if (n != null) return n;
    return type.length <= 2 ? type : type.substring(0, 2);
  }

  @override
  ConsumerState<ClubsScreen> createState() => _ClubsScreenState();
}

/// A wedge shows its loft ("56°") when it has one, like the stamp on the club.
String _code(Club c) {
  final k = _Kind.of(c.type);
  if (k == _Kind.wedge && c.loft != null) return '${c.loft!.toStringAsFixed(c.loft! % 1 == 0 ? 0 : 1)}°';
  return ClubsScreen.short(c.type);
}

class _ClubsScreenState extends ConsumerState<ClubsScreen> {
  _Show _show = _Show.all;
  final _gappingKey = GlobalKey();

  bool _meters(WidgetRef ref) => ref.read(unitFormatterProvider).units == 'Meters';

  @override
  Widget build(BuildContext context) {
    final clubsAsync = ref.watch(clubsProvider);
    final clubs = clubsAsync.valueOrNull ?? const <Club>[];
    final accessories = ref.watch(accessoriesProvider).valueOrNull ?? const <Club>[];
    final meters = ref.watch(unitFormatterProvider).units == 'Meters';
    final unit = meters ? 'm' : 'yd';
    String dist(double yards) => (meters ? yards * 0.9144 : yards).round().toString();

    // Longest first; clubs without a carry after, by loft.
    int byCarry(Club a, Club b) {
      final ad = a.averageDistance, bd = b.averageDistance;
      if (ad != null && bd != null) return bd.compareTo(ad);
      if (ad != null) return -1;
      if (bd != null) return 1;
      return (a.loft ?? 99).compareTo(b.loft ?? 99);
    }

    final sorted = [...clubs]..sort(byCarry);
    final carried = sorted.where((c) => c.averageDistance != null && _Kind.of(c.type) != _Kind.putt).toList();
    final gaps = [for (var i = 0; i + 1 < carried.length; i++) (carried[i], carried[i + 1], carried[i].averageDistance! - carried[i + 1].averageDistance!)];
    final biggest = gaps.isEmpty ? null : gaps.reduce((a, b) => b.$3 > a.$3 ? b : a);
    final withCarry = clubs.where((c) => c.averageDistance != null).length;

    bool shown(_Kind k) => switch (_show) {
          _Show.all => true,
          _Show.woods => k == _Kind.wood,
          _Show.irons => k == _Kind.iron,
          _Show.wedges => k == _Kind.wedge || k == _Kind.putt,
        };

    final groups = <(String, _Kind, IconData?, List<Club>)>[
      ('Woods and hybrids', _Kind.wood, null, sorted.where((c) => _Kind.of(c.type) == _Kind.wood).toList()),
      ('Irons', _Kind.iron, null, sorted.where((c) => _Kind.of(c.type) == _Kind.iron).toList()),
      ('Wedges and putter', _Kind.wedge, null, sorted.where((c) => _Kind.of(c.type) == _Kind.wedge || _Kind.of(c.type) == _Kind.putt).toList()),
    ].where((g) => g.$4.isNotEmpty && shown(g.$2)).toList();

    final subtitle = clubs.isEmpty
        ? 'Add your clubs and how far you carry each one'
        : '${clubs.length} ${clubs.length == 1 ? 'club' : 'clubs'}${withCarry == 0 ? '' : ' · $withCarry with a carry'}';

    return FoPage(
      // Built all the way down so See gapping can scroll to the chart.
      cacheExtent: const ScrollCacheExtent.pixels(4000),
      actions: [FoRoundButton(LucideIcons.plus, 'Add a club', () => _openItem(accessory: false))],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('My bag', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            const SizedBox(height: 2),
            Text(subtitle, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 24),
        if (clubs.length >= 4) ...[
          _Segments(selected: _show, onChanged: (s) => setState(() => _show = s)),
          const SizedBox(height: 24),
        ],
        _Hero(
          count: clubs.length,
          biggest: biggest != null && biggest.$3 >= _bigGap ? '${_code(biggest.$1)} to ${_code(biggest.$2)}' : null,
          onAdd: () => _openItem(accessory: false),
          onGapping: gaps.isEmpty
              ? null
              : () {
                  final ctx = _gappingKey.currentContext;
                  if (ctx == null) return;
                  // Land the heading just below the pinned back and add buttons.
                  final view = Scrollable.of(ctx).position.viewportDimension;
                  Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic, alignment: (kFoTopBarSpace + 8) / view);
                },
        ),
        if (gaps.isNotEmpty) ...[
          const SizedBox(height: 24),
          FoStats([
            FoStat('Longest', dist(carried.first.averageDistance!), carried.first.type, Fo.green, unit: unit),
            FoStat('Average gap', dist((carried.first.averageDistance! - carried.last.averageDistance!) / gaps.length), '${_code(carried.first)} to ${_code(carried.last)}', Fo.blue,
                unit: unit),
            FoStat('Biggest gap', dist(biggest!.$3), '${_code(biggest.$1)} to ${_code(biggest.$2)}', Fo.orange, unit: unit),
          ]),
        ],
        if (clubsAsync.isLoading && clubs.isEmpty)
          const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CupertinoActivityIndicator()))
        else if (clubs.isEmpty) ...[
          const SizedBox(height: 24),
          _StandardSet(onAdd: _addStandardSet),
        ],
        for (final (name, kind, _, rows) in groups) ...[
          const SizedBox(height: 24),
          _GroupHeader(name: name, kind: kind, trailing: 'Carry'),
          const SizedBox(height: 10),
          FoRowsCard(inset: 68, children: [
            for (final c in rows)
              _ClubRow(
                club: c,
                carry: _Kind.of(c.type) == _Kind.putt ? 'Putts' : (c.averageDistance == null ? null : dist(c.averageDistance!)),
                unit: _Kind.of(c.type) == _Kind.putt ? '' : ' $unit',
                onTap: () => _openItem(accessory: false, existing: c),
                onDelete: () => _delete(c),
              ),
          ]),
        ],
        if (carried.length >= 2) ...[
          const SizedBox(height: 24),
          _Gapping(
            key: _gappingKey,
            clubs: carried.where((c) => shown(_Kind.of(c.type))).toList(),
            // Only the gaps between clubs on show, so the note matches the bars.
            gaps: gaps.where((g) => shown(_Kind.of(g.$1.type)) && shown(_Kind.of(g.$2.type))).toList(),
            unit: unit,
            dist: dist,
            meters: meters,
          ),
        ],
        if (_show == _Show.all) ...[
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Expanded(child: Semantics(header: true, child: Text('Accessories', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)))),
              Text('Not one of the 14', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
          const SizedBox(height: 10),
          FoRowsCard(inset: 68, children: [
            for (final a in accessories) _ClubRow(club: a, accessory: true, onTap: () => _openItem(accessory: true, existing: a), onDelete: () => _delete(a)),
            _AddRow(text: accessories.isEmpty ? 'Add your bag, sticks, rangefinder…' : 'Add an accessory', onTap: () => _openItem(accessory: true)),
          ]),
          if (clubs.isNotEmpty || accessories.isNotEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Tap anything to edit it or add a photo. Swipe left to remove it.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ),
          ],
        ],
      ],
    );
  }

  Future<void> _addStandardSet() async {
    final db = ref.read(databaseProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    for (final t in ClubsScreen._standardSet) {
      await db.into(db.clubs).insert(ClubsCompanion.insert(userId: user.uid, type: t));
    }
    ref.read(achievementServiceProvider).checkAllAchievements(user.uid);
    if (mounted) TopNotification.showSuccess(context, '${ClubsScreen._standardSet.length} clubs added');
  }

  /// Opens the add/edit sheet; saving inserts a new item or updates [existing].
  void _openItem({required bool accessory, Club? existing}) {
    showObSheet(
      context,
      (_) => _ItemSheet(
        accessory: accessory,
        existing: existing,
        meters: _meters(ref),
        onSave: (values) => _save(accessory: accessory, existing: existing, values: values),
        onDelete: existing == null ? null : () => _delete(existing),
      ),
    );
  }

  Future<void> _save({required bool accessory, Club? existing, required _ItemValues values}) async {
    final db = ref.read(databaseProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    String? blank(String v) => v.trim().isEmpty ? null : v.trim();
    final companion = ClubsCompanion(
      type: drift.Value(values.name),
      brand: drift.Value(blank(values.brand)),
      model: drift.Value(blank(values.model)),
      loft: drift.Value(accessory ? null : values.loft),
      averageDistance: drift.Value(accessory ? null : values.carry),
      notes: drift.Value(blank(values.notes)),
      photoUrl: drift.Value(values.photoPath),
      kind: drift.Value(accessory ? 'accessory' : 'club'),
    );
    if (existing == null) {
      await db.into(db.clubs).insert(companion.copyWith(userId: drift.Value(user.uid)));
      if (!accessory) ref.read(achievementServiceProvider).checkAllAchievements(user.uid);
    } else {
      await (db.update(db.clubs)..where((c) => c.id.equals(existing.id))).write(companion);
    }
  }

  Future<void> _delete(Club c) async {
    final db = ref.read(databaseProvider);
    await (db.delete(db.clubs)..where((x) => x.id.equals(c.id))).go();
    if (mounted) TopNotification.showSuccess(context, '${c.type} removed');
  }
}

extension on String {
  String ifBlank(String other) => trim().isEmpty ? other : this;
}

Widget _photoOr(String? path, Widget fallback, {BoxFit fit = BoxFit.cover}) {
  if (path == null) return fallback;
  return path.startsWith('http')
      ? Image.network(path, fit: fit, errorBuilder: (_, _, _) => fallback)
      : Image.file(File(path), fit: fit, errorBuilder: (_, _, _) => fallback);
}

class _Segments extends StatelessWidget {
  const _Segments({required this.selected, required this.onChanged});
  final _Show selected;
  final ValueChanged<_Show> onChanged;

  static const _labels = {_Show.all: 'All', _Show.woods: 'Woods', _Show.irons: 'Irons', _Show.wedges: 'Wedges'};

  @override
  Widget build(BuildContext context) => Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          for (final s in _Show.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: s == selected,
                label: _labels[s],
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (s == selected) return;
                    HapticFeedback.selectionClick();
                    onChanged(s);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: s == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                    child: Text(_labels[s]!,
                        maxLines: 1,
                        style: Fo.t(15, weight: s == selected ? FontWeight.w600 : FontWeight.w500, color: s == selected ? _segSelFg : null, height: 20 / 15)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// How full the bag is, out of the 14 clubs the Rules allow.
class _Hero extends StatelessWidget {
  const _Hero({required this.count, required this.biggest, required this.onAdd, required this.onGapping});
  final int count;
  final String? biggest;
  final VoidCallback onAdd;
  final VoidCallback? onGapping;

  @override
  Widget build(BuildContext context) {
    final left = 14 - count;
    final note = count > 14
        ? 'That’s more than 14. Take ${count - 14} out before a round: the Rules allow 14.'
        : left == 0
            ? 'All 14. Fully Loaded is yours.'
            : '${left == 1 ? 'One more club unlocks' : '$left more clubs unlock'} Fully Loaded.${biggest == null ? '' : ' Your biggest gap is $biggest.'}';
    final white = Colors.white.withValues(alpha: .85);
    return FoGradCard(
      tone: FoTone.blue,
      label: '$count of 14 clubs. $note',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('In the bag', style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15)),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text('$count', style: Fo.t(48, weight: FontWeight.w700, color: Colors.white, height: 54 / 48, spacing: -1)),
                const SizedBox(width: 6),
                Text('of 14', style: Fo.t(17, color: white, height: 22 / 17)),
              ]),
            ]),
          ),
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(14)),
            child: const Icon(LucideIcons.briefcase, size: 22, color: Colors.white),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          for (var i = 0; i < 14; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(color: i < count ? Colors.white : Colors.white.withValues(alpha: .3), borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 14),
        Text(note, style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: FoPill(label: 'Add a club', onTap: onAdd, background: Colors.white, foreground: const Color(0xFF1F6FD1), height: 40)),
          if (onGapping != null) ...[
            const SizedBox(width: 10),
            Expanded(child: FoPill(label: 'See gapping', onTap: onGapping, background: Colors.white.withValues(alpha: .2), foreground: Colors.white, height: 40)),
          ],
        ]),
      ]),
    );
  }
}

class _StandardSet extends StatelessWidget {
  const _StandardSet({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Start with a standard set?', style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20)),
          const SizedBox(height: 4),
          Text('Driver to putter, 11 clubs. Tap any of them afterwards to add its details, carry and a photo.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          const SizedBox(height: 16),
          FoPill(label: 'Add the standard set', onTap: onAdd, background: Fo.green, foreground: Fo.onAccent, height: 44),
        ]),
      );
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.name, required this.kind, required this.trailing});
  final String name;
  final _Kind kind;
  final String trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(gradient: kind.tone.gradient, borderRadius: BorderRadius.circular(8)),
            child: CustomPaint(painter: _ClubIcon(kind)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Semantics(header: true, child: Text(name, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)))),
          Text(trailing, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ]),
      );
}

/// A club head drawn in white: wood, iron or wedge (the putter's section
/// shares the wedge).
class _ClubIcon extends CustomPainter {
  _ClubIcon(this.kind);
  final _Kind kind;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 24-unit grid, inset to 15 of the 26 points.
    final s = 15 / 24;
    canvas.translate((size.width - 15) / 2, (size.height - 15) / 2);
    canvas.scale(s);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 / s * .75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (kind) {
      case _Kind.wood:
        path
          ..moveTo(4, 16)
          ..cubicTo(4, 11, 8, 8, 13, 8)
          ..cubicTo(17, 8, 20, 10, 20, 13)
          ..cubicTo(20, 16, 17, 18, 12, 18)
          ..lineTo(6, 18)
          ..arcToPoint(const Offset(4, 16), radius: const Radius.circular(2))
          ..close();
      case _Kind.iron:
        path
          ..moveTo(8, 3)
          ..lineTo(8, 13)
          ..moveTo(5, 13)
          ..lineTo(14, 13)
          ..lineTo(17, 19)
          ..lineTo(5, 19)
          ..close();
      case _Kind.wedge || _Kind.putt:
        path
          ..moveTo(7, 3)
          ..lineTo(9, 14)
          ..moveTo(5, 14)
          ..lineTo(12, 13)
          ..lineTo(18, 17)
          ..lineTo(17, 20)
          ..lineTo(6, 20)
          ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ClubIcon old) => old.kind != kind;
}

/// One club or accessory: its code (or photo), name, make and loft, carry.
class _ClubRow extends StatelessWidget {
  const _ClubRow({required this.club, required this.onTap, required this.onDelete, this.carry, this.unit = '', this.accessory = false});
  final Club club;
  final String? carry;
  final String unit;
  final bool accessory;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final kind = _Kind.of(club.type);
    final details = [
      club.brand,
      club.model,
      if (!accessory && club.loft != null) '${club.loft!.toStringAsFixed(club.loft! % 1 == 0 ? 0 : 1)}°',
      if (accessory) club.notes,
    ].whereType<String>().where((x) => x.isNotEmpty).join(' · ').ifBlank(accessory ? 'Tap to add details' : 'Tap to add the make and loft');
    final fallback = Center(
      child: accessory
          ? Icon(LucideIcons.backpack, size: 20, color: Fo.sec)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(_code(club), style: Fo.t(15, weight: FontWeight.w700, color: kind.fg)),
              ),
            ),
    );

    return Dismissible(
      key: ValueKey(club.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: Fo.destructive,
        child: const Icon(LucideIcons.trash2, color: Colors.white),
      ),
      onDismissed: (_) => onDelete(),
      child: Semantics(
        button: true,
        label: '${club.type}, $details${carry == null ? '' : ', $carry$unit'}. Edit',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ColoredBox(
            color: Ob.cardFill,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 62),
              child: Padding(
                padding: const EdgeInsets.only(left: 16, right: 12),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: accessory ? Fo.fill : kind.tint, borderRadius: BorderRadius.circular(12)),
                    child: _photoOr(club.photoUrl, fallback),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(club.type, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                        const SizedBox(height: 1),
                        Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                      ]),
                    ),
                  ),
                  if (!accessory) ...[
                    const SizedBox(width: 10),
                    carry == null
                        ? Text('Add carry', style: Fo.t(15, color: Fo.sec, height: 20 / 15))
                        : Text.rich(
                            TextSpan(children: [
                              TextSpan(text: carry),
                              TextSpan(text: unit, style: Fo.t(13, weight: FontWeight.w500, color: Fo.sec)),
                            ]),
                            style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                          ),
                  ],
                  const SizedBox(width: 6),
                  Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: text,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.only(left: 16, right: 16),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(12)),
                  child: Icon(LucideIcons.plus, size: 20, color: Fo.green),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, color: Fo.green, height: 22 / 17))),
              ]),
            ),
          ),
        ),
      );
}

/// Carry bars, longest first, with any gap of [_bigGap] or more called out.
class _Gapping extends StatelessWidget {
  const _Gapping({super.key, required this.clubs, required this.gaps, required this.unit, required this.dist, required this.meters});
  final List<Club> clubs;
  final List<(Club, Club, double)> gaps;
  final String unit;
  final String Function(double yards) dist;
  final bool meters;

  @override
  Widget build(BuildContext context) {
    final longest = clubs.isEmpty ? 1.0 : clubs.first.averageDistance!;
    final gapAfter = {for (final g in gaps) g.$1.id: g};
    final small = gaps.where((g) => g.$3 < _bigGap).map((g) => g.$3).toList()..sort();
    final big = gaps.where((g) => g.$3 >= _bigGap).toList();
    final String note;
    final other = big.isEmpty ? '' : ' other';
    if (small.isEmpty) {
      note = '';
    } else if (small.length == 1 || dist(small.first) == dist(small.last)) {
      note = 'Your$other ${small.length == 1 ? 'gap is' : 'gaps are all'} ${dist(small.first)} $unit. ';
    } else {
      note = 'Your$other gaps are ${dist(small.first)} to ${dist(small.last)} $unit. ';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Semantics(header: true, child: Text('Gapping', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)))),
          Text(meters ? 'Carry, metres' : 'Carry, yards', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ]),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: LayoutBuilder(builder: (context, box) {
          // Room for the code (30 + 10) and the number after the bar (~44).
          final maxBar = box.maxWidth - 40 - 44;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, c) in clubs.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              Semantics(
                label: '${c.type}, ${dist(c.averageDistance!)} $unit',
                excludeSemantics: true,
                child: SizedBox(
                  height: 20,
                  child: Row(children: [
                    SizedBox(width: 30, child: Text(_code(c), maxLines: 1, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13))),
                    const SizedBox(width: 10),
                    Container(
                      width: (c.averageDistance! / longest * maxBar).clamp(8, maxBar).toDouble(),
                      height: 12,
                      decoration: BoxDecoration(gradient: _Kind.of(c.type).tone.gradient, borderRadius: BorderRadius.circular(6)),
                    ),
                    const SizedBox(width: 10),
                    Text(dist(c.averageDistance!), style: Fo.t(13, weight: FontWeight.w600, height: 18 / 13)),
                  ]),
                ),
              ),
              if (gapAfter[c.id] case final g? when g.$3 >= _bigGap) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.only(left: 40),
                  child: Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(color: _warnTint, borderRadius: BorderRadius.circular(12)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(LucideIcons.triangleAlert, size: 13, color: Fo.orange),
                      const SizedBox(width: 4),
                      Text('${dist(g.$3)} $unit gap to the ${g.$2.type.toLowerCase()}', style: Fo.t(13, weight: FontWeight.w600, color: Fo.orange, height: 18 / 13)),
                    ]),
                  ),
                ),
              ],
            ],
          ]);
        }),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text('${note}Carries are the ones you set for each club, or saved after a range session.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ),
    ]);
  }
}

class _ItemValues {
  const _ItemValues({required this.name, required this.brand, required this.model, this.loft, this.carry, required this.notes, this.photoPath});
  final String name, brand, model, notes;
  final double? loft, carry;
  final String? photoPath;
}

/// Add or edit one thing in the bag: a club (loft, carry) or an accessory.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.accessory, this.existing, required this.meters, required this.onSave, this.onDelete});
  final bool accessory;
  final Club? existing;
  /// Carries are kept in yards; the field shows and takes the player's units.
  final bool meters;
  final Future<void> Function(_ItemValues values) onSave;
  final VoidCallback? onDelete;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final _name = TextEditingController(text: widget.existing?.type ?? '');
  late final _brand = TextEditingController(text: widget.existing?.brand ?? '');
  late final _model = TextEditingController(text: widget.existing?.model ?? '');
  late final _loft = TextEditingController(text: _num(widget.existing?.loft));
  late final _carry = TextEditingController(
      text: widget.existing?.averageDistance == null ? '' : (widget.meters ? widget.existing!.averageDistance! * 0.9144 : widget.existing!.averageDistance!).round().toString());
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late String? _photo = widget.existing?.photoUrl;
  File? _newPhoto;
  final _picker = ImagePicker();
  bool _saving = false;
  bool _confirmRemove = false;

  static String _num(double? v) => v == null ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

  static const _quickClubs = ['Driver', '3 wood', '5 wood', '4 hybrid', '4 iron', '5 iron', '6 iron', '7 iron', '8 iron', '9 iron', 'Pitching wedge', 'Gap wedge', 'Sand wedge', 'Lob wedge', 'Putter'];
  static const _quickAccessories = ['Golf bag', 'Alignment sticks', 'Rangefinder', 'Umbrella', 'Glove', 'Balls', 'Tees', 'Towel', 'Headcovers', 'Push cart', 'Ball marker', 'Divot tool'];

  @override
  void dispose() {
    for (final c in [_name, _brand, _model, _loft, _carry, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    final picked = await _picker.pickImage(source: source, imageQuality: 70);
    if (picked != null) setState(() => _newPhoto = File(picked.path));
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      var path = _photo;
      if (_newPhoto != null) {
        // Keep a copy in app documents so the photo survives cache clears.
        final dir = await getApplicationDocumentsDirectory();
        path = (await _newPhoto!.copy(p.join(dir.path, 'bag_${DateTime.now().millisecondsSinceEpoch}.jpg'))).path;
      }
      await widget.onSave(_ItemValues(
        name: _name.text.trim(),
        brand: _brand.text,
        model: _model.text,
        loft: double.tryParse(_loft.text.trim()),
        carry: switch (double.tryParse(_carry.text.trim())) {
          final v? => widget.meters ? v / 0.9144 : v,
          null => null,
        },
        notes: _notes.text,
        photoPath: path,
      ));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        TopNotification.showError(context, 'Couldn\'t save it. Try again.');
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final what = widget.accessory ? 'accessory' : 'club';
    final hasPhoto = _newPhoto != null || _photo != null;
    final quick = widget.accessory ? _quickAccessories : _quickClubs;

    return ObSheet(
      title: editing ? 'Edit ${widget.existing!.type}' : 'Add ${widget.accessory ? 'an accessory' : 'a club'}',
      subtitle: widget.accessory ? 'Kept in your bag list. It won\'t show up in practice or scoring.' : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .72),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GestureDetector(
              onTap: () => _photoOptions(context, hasPhoto),
              child: Container(
                height: 150,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Ob.cardFill,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: hasPhoto ? Ob.lime : Ob.creamA(.12), width: 1.5),
                ),
                child: Stack(fit: StackFit.expand, children: [
                  if (_newPhoto != null)
                    Image.file(_newPhoto!, fit: BoxFit.cover)
                  else if (_photo != null)
                    _photoOr(_photo, const SizedBox())
                  else
                    Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(LucideIcons.camera, color: Ob.creamA(.6), size: 26),
                      const SizedBox(height: 6),
                      Text('Add a photo (optional)', style: Ob.body(13, weight: FontWeight.w700, color: Ob.creamA(.7))),
                    ]),
                  if (hasPhoto)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: Ob.bg.withValues(alpha: .8), borderRadius: BorderRadius.circular(999)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(LucideIcons.camera, size: 14, color: Ob.cream),
                          const SizedBox(width: 6),
                          Text('Change', style: Ob.body(12, weight: FontWeight.w800)),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            ObEyebrow(widget.accessory ? 'What is it?' : 'Which club?'),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final q in quick)
                GestureDetector(
                  onTap: () => setState(() => _name.text = q),
                  child: ObChip(q, on: _name.text == q),
                ),
            ]),
            const SizedBox(height: 10),
            _field(_name, 'Or type it'),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _field(_brand, 'Brand')),
              const SizedBox(width: 8),
              Expanded(child: _field(_model, 'Model')),
            ]),
            if (!widget.accessory) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _field(_loft, 'Loft °', number: true)),
                const SizedBox(width: 8),
                Expanded(child: _field(_carry, widget.meters ? 'Carry (m)' : 'Carry (yd)', number: true)),
              ]),
            ],
            const SizedBox(height: 10),
            _field(_notes, widget.accessory ? 'Notes, e.g. colour or size' : 'Notes, e.g. shaft, flex, grip', lines: 2),
            const SizedBox(height: 16),
            ObButton(
              onPressed: _name.text.trim().isNotEmpty && !_saving ? _save : null,
              child: Text(_saving ? 'Saving…' : (editing ? 'Save changes' : 'Add to bag'), style: Ob.label(16, weight: FontWeight.w800)),
            ),
            if (editing && widget.onDelete != null) ...[
              const SizedBox(height: 8),
              ObButton(
                tone: ObButtonTone.dark,
                onPressed: () {
                  if (!_confirmRemove) {
                    setState(() => _confirmRemove = true);
                    return;
                  }
                  Navigator.pop(context);
                  widget.onDelete!();
                },
                child: Text(_confirmRemove ? 'Tap again to remove this $what' : 'Remove from bag', style: Ob.label(15, weight: FontWeight.w800).copyWith(color: Ob.warn)),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  void _photoOptions(BuildContext context, bool hasPhoto) {
    Widget tile(IconData icon, String text, VoidCallback onTap, {Color color = Ob.lime}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ObSelectTile(
            selected: false,
            onTap: onTap,
            child: Row(children: [Icon(icon, color: color), const SizedBox(width: 12), Text(text, style: Ob.body(15, weight: FontWeight.w700))]),
          ),
        );
    showObSheet(
      context,
      (ctx) => ObSheet(
        title: hasPhoto ? 'Change the photo' : 'Add a photo',
        child: Column(children: [
          tile(LucideIcons.camera, 'Take a photo', () {
            Navigator.pop(ctx);
            _pick(ImageSource.camera);
          }),
          tile(LucideIcons.image, 'Choose from photos', () {
            Navigator.pop(ctx);
            _pick(ImageSource.gallery);
          }),
          if (hasPhoto)
            tile(LucideIcons.trash2, 'Remove the photo', () {
              Navigator.pop(ctx);
              setState(() {
                _newPhoto = null;
                _photo = null;
              });
            }, color: Ob.warn),
        ]),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label, {bool number = false, int lines = 1}) {
    return TextField(
      controller: controller,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      maxLines: lines,
      cursorColor: Ob.lime,
      onChanged: (_) => setState(() {}),
      style: Ob.body(15, weight: FontWeight.w700),
      decoration: obInput(label),
    );
  }
}
