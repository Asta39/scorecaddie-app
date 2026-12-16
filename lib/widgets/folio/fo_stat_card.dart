import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../screens/onboarding/ob_style.dart';
import 'folio.dart';

/// Pieces shared by the Stats and Practice stats pages: the headline cards
/// with a small chart, the rows in Trends and the month chips.

const _chipOn = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _chipOnText = ObColor(Color(0xFFF2F2F7), Color(0xFF000000));

/// A headline card: title, caption, a big value and a small chart from
/// [from] to [to].
class FoStatCard extends StatelessWidget {
  const FoStatCard({super.key, required this.title, required this.cap, required this.value, this.unit, required this.color, required this.chart, required this.from, required this.to});
  final String title, cap, value, from, to;
  final String? unit;
  final Color color;
  final FoSpark chart;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title, $value${unit == null ? '' : ' $unit'}, $cap',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 168),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: Fo.t(15, weight: FontWeight.w600, color: color, height: 20 / 15),
            ),
            Text(
              cap,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: Fo.t(30, weight: FontWeight.w700, height: 36 / 30, spacing: -0.5),
                ),
                if (unit != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    unit!,
                    style: Fo.t(15, weight: FontWeight.w600, color: Fo.sec),
                  ),
                ],
              ],
            ),
            const Spacer(),
            const SizedBox(height: 8),
            SizedBox(height: 54, child: CustomPaint(painter: _SparkPainter(chart, Fo.sep))),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  from,
                  style: Fo.t(11, color: Fo.sec, height: 13 / 11),
                ),
                const Spacer(),
                Text(
                  to,
                  style: Fo.t(11, color: Fo.sec, height: 13 / 11),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Four [FoStatCard]s in two rows of two, each row as tall as its taller card.
class FoStatGrid extends StatelessWidget {
  const FoStatGrid(this.cards, {super.key});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[i]),
                const SizedBox(width: 10),
                Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox()),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A small chart: bars, or a line with dots. Points are (x from 0 to 1, value).
/// With [slots], bars fill even slots (months); otherwise they're thin marks
/// on their day.
class FoSpark {
  const FoSpark({required this.points, required this.color, this.bars = false, this.slots, this.daily = false});
  final List<(double, double)> points;
  final Color color;
  final bool bars, daily;
  final int? slots;
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.s, this.base);
  final FoSpark s;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawLine(Offset(0, h - .5), Offset(w, h - .5), Paint()..color = base);
    if (s.points.isEmpty) return;
    final fill = Paint()..color = s.color;

    if (s.bars) {
      final hi = s.points.map((p) => p.$2).fold<double>(0, math.max);
      if (hi <= 0) return;
      for (final (x, v) in s.points) {
        if (v <= 0) continue;
        final bh = math.max(3.0, v / hi * (h - 2));
        final Rect r;
        if (s.slots != null) {
          final n = s.slots!;
          final bw = (w - 8 * (n - 1)) / n;
          final i = n == 1 ? 0 : (x * (n - 1)).round();
          r = Rect.fromLTWH(i * (bw + 8), h - bh, bw, bh);
        } else {
          r = Rect.fromLTWH(4 + x * (w - 8) - 3, h - bh, 6, bh);
        }
        canvas.drawRRect(RRect.fromRectAndCorners(r, topLeft: const Radius.circular(3), topRight: const Radius.circular(3)), fill);
      }
      return;
    }

    var lo = s.points.map((p) => p.$2).reduce(math.min), hi = s.points.map((p) => p.$2).reduce(math.max);
    if (hi - lo < 1) {
      lo -= 1;
      hi += 1;
    }
    Offset pt((double, double) p) => Offset(4 + p.$1 * (w - 8), 4 + (hi - p.$2) / (hi - lo) * (h - 8));
    final pts = s.points.map(pt).toList();
    if (pts.length > 1) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    for (final p in pts) {
      canvas.drawCircle(p, s.daily ? 3 : 2.5, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => true;
}

/// One line in Trends: the value now, and which way it went.
class FoTrendItem {
  FoTrendItem(this.label, this.now, this.before, this.color, {this.whole = false, this.higherIsBetter = false, this.suffix = ''});
  final String label;
  final double? now, before;
  final Color color;
  final bool whole;

  /// Shown after the value and the change, as in "68%".
  final String suffix;

  /// More sessions is better; a lower score or index is better.
  final bool higherIsBetter;

  String _fmt(double v) => '${whole ? '${v.round()}' : v.toStringAsFixed(1)}$suffix';

  Widget build() {
    // Whole values compare as shown, so 68.4 against 67.6 is no change.
    final n = whole ? now?.roundToDouble() : now, b = whole ? before?.roundToDouble() : before;
    final double change;
    final String shown, said;
    if (n == null || b == null) {
      change = 0;
      shown = ''; // the dash alone
      said = 'nothing to compare with';
    } else if ((n - b).abs() < 0.05) {
      change = 0;
      shown = '0';
      said = 'no change';
    } else {
      change = n - b;
      shown = _fmt((n - b).abs());
      said = '${n < b ? 'down' : 'up'} ${_fmt((n - b).abs())} from ${_fmt(b)}';
    }
    final value = n == null ? '—' : _fmt(n);
    return Semantics(
      label: '$label $value, $said',
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(width: 40, child: FoTrend(change: change, value: shown, higherIsBetter: higherIsBetter)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                ),
                Text(
                  value,
                  style: Fo.t(17, weight: FontWeight.w600, color: color, height: 22 / 17),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Trends card: four [FoTrendItem]s in a 2×2 grid, then [note].
class FoTrendsCard extends StatelessWidget {
  const FoTrendsCard({super.key, required this.items, required this.note});
  final List<FoTrendItem> items;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var row = 0; row * 2 < items.length; row++) ...[
            if (row > 0) const SizedBox(height: 18),
            Row(
              children: [
                for (var col = 0; col < 2; col++) ...[
                  if (col > 0) const SizedBox(width: 12),
                  Expanded(child: row * 2 + col < items.length ? items[row * 2 + col].build() : const SizedBox()),
                ],
              ],
            ),
          ],
          const SizedBox(height: 18),
          Container(height: 1, color: Fo.sep),
          const SizedBox(height: 12),
          Text(
            note,
            style: Fo.t(13, color: Fo.sec, height: 18 / 13),
          ),
        ],
      ),
    );
  }
}

/// "All time" and then each month, newest first, running off both edges.
/// [pick] is the month shown, or null for all time.
class FoMonthChips extends StatelessWidget {
  const FoMonthChips({super.key, required this.months, required this.pick, required this.onPick});
  final List<DateTime> months;
  final DateTime? pick;
  final ValueChanged<DateTime?> onPick;

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    final options = <(DateTime?, String)>[(null, 'All time'), for (final m in months) (m, DateFormat(m.year == year ? 'MMM' : 'MMM y').format(m))];
    return SizedBox(
      height: 34,
      child: LayoutBuilder(
        builder: (context, c) => OverflowBox(
          minWidth: c.maxWidth + 32,
          maxWidth: c.maxWidth + 32,
          child: SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: options.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final (m, l) = options[i];
                final on = m == pick;
                return Semantics(
                  button: true,
                  selected: on,
                  label: m == null ? 'All time' : DateFormat('MMMM y').format(m),
                  excludeSemantics: true,
                  child: FoPress(
                    onTap: () => onPick(m),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: on ? _chipOn : Ob.cardFill, borderRadius: BorderRadius.circular(17)),
                      child: Text(
                        l,
                        style: Fo.t(15, weight: FontWeight.w600, color: on ? _chipOnText : null),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A section heading, with an optional line under it.
class FoH2 extends StatelessWidget {
  const FoH2(this.text, {super.key, this.sub});
  final String text;
  final String? sub;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            text,
            style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2),
          ),
        ),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(
            sub!,
            style: Fo.t(15, color: Fo.sec, height: 20 / 15),
          ),
        ],
      ],
    ),
  );
}
