import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/course_logo_helper.dart';
import 'ob_goo.dart';
import 'ob_style.dart';
import 'ob_widgets.dart';

/// Building blocks for the in-app screens, matching the design canvas.

/// Standard card: #142519, radius 24, a faint hairline.
class ObCard extends StatelessWidget {
  const ObCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 24, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(radius), border: Border.all(color: const Color(0x0FFFFFFF))),
      child: child,
    );
    if (onTap == null) return card;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}

/// The greener hero card with a faint lime edge, for the screen's key number.
class ObHeroCard extends StatelessWidget {
  const ObHeroCard({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 18), this.onTap, this.edge});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? edge;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Ob.roleFill,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: edge ?? Ob.lime.withValues(alpha: .18), width: edge == null ? 1 : 2),
      ),
      child: child,
    );
    if (onTap == null) return card;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}

/// Small lime capitals heading a section, with an optional action on the right.
class ObEyebrow extends StatelessWidget {
  const ObEyebrow(this.text, {super.key, this.action, this.onAction, this.trailing});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Semantics(header: true, child: Text(text.toUpperCase(), style: Ob.eyebrow()))),
        ?trailing,
        if (action != null)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onAction,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(action!, style: Ob.body(13, weight: FontWeight.w700, color: Ob.creamA(.62)))),
          ),
      ],
    );
  }
}

/// A mascot beside a goo speech bubble: the app's way of talking to you.
class ObGuideRow extends StatelessWidget {
  const ObGuideRow({super.key, required this.botAsset, required this.botLabel, required this.text, this.size = 88, this.fontSize = 19, this.maxBubble = 236});
  final String botAsset, botLabel, text;
  final double size, fontSize, maxBubble;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Transform.translate(offset: const Offset(-8, 0), child: BotImage(botAsset, size: size, semanticLabel: botLabel)),
        const SizedBox(width: 0),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: ObBubble(
              maxWidth: maxBubble,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Text(text, style: Ob.display(fontSize * .85, color: Ob.cream, height: 1.25).copyWith(fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Screen title row for a tab: display title, optional actions.
class ObTabHeader extends StatelessWidget {
  const ObTabHeader(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          // Tab screens can also open as pages (Range, Caddies); give those a way back.
          if (ModalRoute.of(context)?.canPop ?? false)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ObIconButton(icon: Icons.chevron_left_rounded, label: 'Back', onPressed: () => Navigator.of(context).maybePop()),
            ),
          Expanded(child: Semantics(header: true, child: Text(title, style: Ob.display(34, height: 1.05)))),
          for (final a in actions) Padding(padding: const EdgeInsets.only(left: 10), child: a),
        ],
      ),
    );
  }
}

/// A pill chip: lime-tinted when [on], otherwise a quiet grey.
class ObChip extends StatelessWidget {
  const ObChip(this.text, {super.key, this.on = false, this.color});
  final String text;
  final bool on;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // [color] tints the chip only while it's on, so a row of coloured
    // filter chips still shows which one is picked.
    final c = on ? (color ?? Ob.lime) : Ob.creamA(.78);
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: on ? c.withValues(alpha: .14) : Colors.white.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(999),
      ),
      // widthFactor keeps the chip hugging its label inside a Wrap.
      child: Center(widthFactor: 1, child: Text(text, style: Ob.label(12).copyWith(color: c))),
    );
  }
}

/// A club crest on white: the bundled logo if we have one, else an initial.
class ObCrest extends StatelessWidget {
  const ObCrest(this.courseName, {super.key, this.size = 48, this.radius = 14, this.logoUrl});
  final String courseName;
  final double size, radius;
  final String? logoUrl;

  @override
  Widget build(BuildContext context) {
    final asset = CourseLogoHelper.getLogoAssetPath(courseName);
    final initial = Center(child: Text(courseName.isEmpty ? '?' : courseName[0].toUpperCase(), style: Ob.display(size * .45, color: Ob.creamA(.7))));
    Widget img;
    if (logoUrl != null && logoUrl!.isNotEmpty) {
      img = Image.network(logoUrl!, fit: BoxFit.contain, errorBuilder: (_, _, _) => initial);
    } else if (asset != null) {
      img = Image.asset(asset, fit: BoxFit.contain, errorBuilder: (_, _, _) => initial);
    } else {
      img = initial;
    }
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .07),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Ob.bg, borderRadius: BorderRadius.circular(radius), border: Border.all(color: Ob.hairline, width: .5)),
      child: img,
    );
  }
}

/// A 1px separator inset from the card's edges.
class ObHair extends StatelessWidget {
  const ObHair({super.key});
  @override
  Widget build(BuildContext context) => Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 16), color: const Color(0x0FFFFFFF));
}

/// Label over a value, for split cards and stat tiles.
class ObStat extends StatelessWidget {
  const ObStat(this.label, this.value, {super.key, this.valueSize = 30, this.valueColor, this.valueWidget});
  final String label, value;
  final double valueSize;
  final Color? valueColor;
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Ob.body(12, weight: FontWeight.w600, color: Ob.creamA(.6))),
          const SizedBox(height: 6),
          valueWidget ?? Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Ob.display(valueSize, height: 1, color: valueColor ?? Ob.cream)),
        ],
      ),
    );
  }
}

/// This week, Monday to Sunday. Days you played are lime and consecutive ones
/// melt into one liquid bar; today is a dashed lime ring.
class ObWeekDots extends StatelessWidget {
  const ObWeekDots({super.key, required this.played, required this.today});

  /// Seven flags, Monday first.
  final List<bool> played;

  /// 0 = Monday.
  final int today;

  @override
  Widget build(BuildContext context) {
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final days = [for (var i = 0; i < 7; i++) if (played[i]) labels[i]];
    return Semantics(
      label: days.isEmpty ? 'No rounds yet this week' : 'Played this week on ${days.length} day${days.length == 1 ? '' : 's'}',
      child: SizedBox(
        height: 64,
        child: CustomPaint(painter: _WeekPainter(played, today), child: const SizedBox.expand()),
      ),
    );
  }
}

class _WeekPainter extends GooPainter {
  _WeekPainter(this.played, this.today) : super(sigma: 6);
  final List<bool> played;
  final int today;

  double _cx(Size s, int i) => 20 + i * ((s.width - 40) / 6);

  @override
  EdgeInsets get overflow => const EdgeInsets.all(12);

  @override
  void paintShapes(Canvas c, Size s) {
    final p = Paint()..color = Ob.lime;
    for (var i = 0; i < 7; i++) {
      if (played[i]) c.drawCircle(Offset(_cx(s, i), 20), 19, p);
    }
  }

  @override
  void paintCrisp(Canvas c, Size s) {
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    for (var i = 0; i < 7; i++) {
      final cx = _cx(s, i);
      if (played[i]) {
        final tick = Path()..moveTo(cx - 6, 20.5)..lineTo(cx - 2, 24.5)..lineTo(cx + 6, 15.5);
        c.drawPath(tick, Paint()..color = Ob.ink..style = PaintingStyle.stroke..strokeWidth = 2.6..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
      } else if (i == today) {
        final ring = Paint()..color = Ob.lime..style = PaintingStyle.stroke..strokeWidth = 2;
        const dashes = 12;
        for (var d = 0; d < dashes; d++) {
          final a0 = d * 2 * 3.14159265 / dashes;
          c.drawArc(Rect.fromCircle(center: Offset(cx, 20), radius: 18), a0, 3.14159265 / dashes, false, ring);
        }
      } else {
        c.drawCircle(Offset(cx, 20), 18, Paint()..color = const Color(0x0AFFFFFF));
        c.drawCircle(Offset(cx, 20), 18, Paint()..color = const Color(0x1AFFFFFF)..style = PaintingStyle.stroke..strokeWidth = 1.5);
      }
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: Ob.label(11).copyWith(color: i == today ? Ob.lime : Ob.creamA(.5))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(cx - tp.width / 2, 50));
    }
  }

  @override
  bool shouldRepaint(covariant _WeekPainter old) => old.today != today || old.played.join() != played.join();
}

/// A plain iOS segmented control (the name is kept for its call sites): grey
/// track, white selected segment, a short critically damped slide with no
/// bounce, instant with Reduce Motion.
class ObGooSegmented<T> extends StatelessWidget {
  const ObGooSegmented({super.key, required this.options, required this.selected, required this.onChanged, this.height = 36, this.fontSize = 13, this.accent = Ob.lime});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height, fontSize;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final n = options.length;
    final i = options.indexWhere((o) => o.$1 == selected).clamp(0, n - 1);
    final h = height.clamp(32.0, 40.0);
    final reduce = MediaQuery.of(context).disableAnimations;
    return Container(
      height: h,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: const ObColor(Color(0x1F767680), Color(0x3D767680)), borderRadius: BorderRadius.circular(9)),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / n;
        return Stack(children: [
          AnimatedPositioned(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            left: i * w,
            top: 0,
            bottom: 0,
            width: w,
            child: Container(
              decoration: BoxDecoration(
                color: const ObColor(Color(0xFFFFFFFF), Color(0xFF636366)), // iOS segmented thumb
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: const ObColor(Color(0x0A000000), Color(0x0AFFFFFF)), width: .5),
                boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 3)), BoxShadow(color: Color(0x0A000000), blurRadius: 1, offset: Offset(0, 1))],
              ),
            ),
          ),
          Row(children: [
            for (var k = 0; k < n; k++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: k == i,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (k != i) {
                        HapticFeedback.selectionClick();
                        onChanged(options[k].$1);
                      }
                    },
                    child: Center(
                      child: Text(
                        options[k].$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Ob.body(fontSize, weight: k == i ? FontWeight.w600 : FontWeight.w500, color: Ob.cream),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// An iOS grouped list section: optional grey caps header, white rounded
/// group, hairline separators inset past the leading icon, optional footer.
class ObGroup extends StatelessWidget {
  const ObGroup({super.key, required this.children, this.header, this.footer, this.inset = 16});
  final List<Widget> children;
  final String? header;
  final String? footer;

  /// Where separators start: 16, or past a leading icon (60).
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (header != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
          child: Text(header!.toUpperCase(), style: Ob.eyebrow()),
        ),
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) Padding(padding: EdgeInsets.only(left: inset), child: Container(height: .5, color: Ob.hairline)),
              c,
            ],
          ]),
        ),
      ),
      if (footer != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
          child: Text(footer!, style: Ob.body(13, color: Ob.creamA(.6))),
        ),
    ]);
  }
}

/// One row of an [ObGroup]: title, optional subtitle, a value on the right
/// in tabular digits, and a chevron when it opens something.
class ObRow extends StatelessWidget {
  const ObRow(this.title, {super.key, this.subtitle, this.value, this.valueColor, this.leading, this.trailing, this.onTap, this.titleColor});
  final String title;
  final String? subtitle;
  final String? value;
  final Color? valueColor;
  final Color? titleColor;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: Ob.body(17, weight: FontWeight.w400, color: titleColor ?? Ob.cream)),
              if (subtitle != null) Text(subtitle!, style: Ob.body(13, color: Ob.creamA(.6))),
            ]),
          ),
          if (value != null) ...[const SizedBox(width: 10), Text(value!, style: Ob.body(17, weight: FontWeight.w400, color: valueColor ?? Ob.creamA(.6)))],
          ?trailing,
          if (onTap != null && trailing == null && titleColor == null) ...[const SizedBox(width: 6), Icon(Icons.chevron_right_rounded, size: 22, color: Ob.creamA(.3))],
        ]),
      ),
    );
    if (onTap == null) return row;
    return Semantics(button: true, child: InkWell(onTap: onTap, child: row));
  }
}

/// The square, coloured icon iOS Settings puts at the start of a row.
class ObRowIcon extends StatelessWidget {
  const ObRowIcon(this.icon, this.color, {super.key});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
        child: Icon(icon, size: 17, color: Colors.white),
      );
}
