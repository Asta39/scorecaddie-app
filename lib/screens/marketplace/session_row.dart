import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/coaching_model.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// Date-tile colours for a list of sessions, in turn.
const sessionTileColors = [Color(0xFFE5304F), Color(0xFFEE7A00), Color(0xFF4D4AC8), Color(0xFF178EA4)];

const _fill = ObColor(Color(0xFFEFEFF4), Color(0xFF2C2C2E));
final _kes = NumberFormat('#,###');

/// A coach's session in a list: its next date, name, time and price or how
/// full it is, and Join, Full or Booked.
class CoachSessionRow extends StatelessWidget {
  const CoachSessionRow(this.s, this.at, {super.key, required this.color, required this.booked, required this.onTap, this.showType = false});
  final CoachingSession s;
  final DateTime at;
  final Color color;
  final bool booked;
  final VoidCallback onTap;

  /// Lead the second line with the kind of session ("Clinic · 17:30 …").
  final bool showType;

  @override
  Widget build(BuildContext context) {
    final full = s.status == 'full' || s.enrollmentCount >= s.maxPlayers;
    final today = DateUtils.isSameDay(at, DateTime.now());
    final sub = [
      if (showType) s.sessionType,
      '${today ? 'Today ' : ''}${DateFormat('HH:mm').format(at)}',
      full ? '${s.enrollmentCount} of ${s.maxPlayers} booked' : 'KES ${_kes.format(s.pricePerSession)} a session',
    ].join(' · ');
    final (pill, pillBg, pillFg) = booked ? ('Booked', Fo.tint, Fo.green) : full ? ('Full', _fill, Fo.sec) : ('Join', Fo.tint, Fo.green);
    return Semantics(
      button: true,
      label: '${s.name}, ${DateFormat('EEEE d MMMM').format(at)}, $sub. $pill',
      excludeSemantics: true,
      child: FoPress(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(children: [
              Container(
                width: 46,
                height: 50,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(DateFormat('EEE').format(at).toUpperCase(), style: Fo.t(11, weight: FontWeight.w700, color: Colors.white, height: 13 / 11)),
                  Text('${at.day}', style: Fo.t(20, weight: FontWeight.w700, color: Colors.white, height: 24 / 20)),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(15)),
                child: Text(pill, style: Fo.t(15, weight: FontWeight.w600, color: pillFg)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Rows in one rounded card, with hairlines that start after the leading tile.
class FoRowsCard extends StatelessWidget {
  const FoRowsCard({super.key, required this.children, this.inset = 74});
  final List<Widget> children;
  final double inset;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, c) in children.indexed)
              Stack(children: [
                c,
                if (i < children.length - 1) Positioned(left: inset, right: 0, bottom: 0, child: Container(height: 0.5, color: Fo.sep)),
              ]),
          ]),
        ),
      );
}
