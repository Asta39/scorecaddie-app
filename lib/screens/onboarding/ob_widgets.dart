import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'ob_goo.dart';
import 'ob_style.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Bots
// ═══════════════════════════════════════════════════════════════════════════

/// The characters, rendered from bot-avatars (MIT, libraries.dev) into
/// looping animated WebP: an idle look-around, an excited hop, and asleep.
enum ObBot {
  ball('ball', Color(0xFFF2F5EE), 'your golf-ball avatar'),
  star('star', Color(0xFFB7791F), 'your star coach avatar');

  const ObBot(this.file, this.color, this.label);
  final String file;
  final Color color;
  final String label;

  String get idle => 'assets/bots/${file}_idle.webp';
  String get happy => 'assets/bots/${file}_happy.webp';
  String get sleep => 'assets/bots/${file}_sleep.webp';

  static ObBot forRole(String? role) => switch (role) {
        'coach' => ObBot.star,
        _ => ObBot.ball,
      };
}

class BotImage extends StatelessWidget {
  const BotImage(this.asset, {super.key, required this.size, this.semanticLabel});
  final String asset;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Image.asset(
        asset,
        width: size,
        height: size,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        semanticLabel: semanticLabel,
        excludeFromSemantics: semanticLabel == null,
      );
}

// ═══════════════════════════════════════════════════════════════════════════
// Entrance: content rises 18px while fading in (.55s), staggered by 60ms
// ═══════════════════════════════════════════════════════════════════════════

extension ObRise on Widget {
  /// Content used to rise in on every visit. A utility app stays still:
  /// screens appear complete, so this is now a no-op kept for call sites.
  Widget rise([int step = 0]) => this;
}

// ═══════════════════════════════════════════════════════════════════════════
// Speech bubble: two droplets drip out of the guide and swell into the bubble
// ═══════════════════════════════════════════════════════════════════════════

class ObBubble extends StatefulWidget {
  const ObBubble({super.key, required this.child, this.maxWidth, this.padding = const EdgeInsets.fromLTRB(18, 14, 18, 14)});
  final Widget child;
  final double? maxWidth;
  final EdgeInsets padding;

  @override
  State<ObBubble> createState() => _ObBubbleState();
}

class _ObBubbleState extends State<ObBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Timings in seconds from the prototype, over a 1s controller.
    final grow = CurvedAnimation(parent: _c, curve: const Interval(.12, .87, curve: ObCurves.bubbleGrow));
    final d1 = CurvedAnimation(parent: _c, curve: const Interval(0, .70, curve: ObCurves.drop1));
    final d2 = CurvedAnimation(parent: _c, curve: const Interval(0, .95, curve: ObCurves.drop1));
    final text = CurvedAnimation(parent: _c, curve: const Interval(.45, .80, curve: Curves.ease));

    Widget content = Padding(padding: widget.padding, child: widget.child);
    if (widget.maxWidth != null) {
      content = ConstrainedBox(constraints: BoxConstraints(maxWidth: widget.maxWidth!), child: content);
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _BubblePainter(_c, grow, d1, d2)),
        ),
        FadeTransition(opacity: text, child: content),
      ],
    );
  }
}

class _BubblePainter extends GooPainter {
  _BubblePainter(Listenable repaint, this.grow, this.d1, this.d2) : super(sigma: 6, repaint: repaint);
  final Animation<double> grow, d1, d2;

  @override
  EdgeInsets get overflow => const EdgeInsets.fromLTRB(70, 24, 24, 24);

  @override
  void paintShapes(Canvas c, Size s) {
    final p = Paint()..color = Colors.white;
    // Body grows from its bottom-left corner, from 6% × 12% to full size.
    final g = grow.value;
    final sx = .06 + (1 - .06) * g, sy = .12 + (1 - .12) * g;
    c.save();
    c.translate(0, s.height);
    c.scale(sx, sy);
    c.translate(0, -s.height);
    c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(22)), p);
    c.restore();

    void drop(Offset centre, double r, Offset from, double fromScale, double t) {
      final k = fromScale + (1 - fromScale) * t;
      final o = Offset.lerp(from, Offset.zero, t)!;
      c.drawCircle(centre + o, r * k, p);
    }

    drop(Offset(2, s.height * .86), 9, const Offset(-46, 6), .3, d1.value);
    drop(Offset(-15, s.height * .97), 5, const Offset(-30, 4), .2, d2.value);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ═══════════════════════════════════════════════════════════════════════════
// Page dots: worm indicator on two critically damped springs
// ═══════════════════════════════════════════════════════════════════════════

class ObWormDots extends StatefulWidget {
  const ObWormDots({super.key, required this.index, this.count = 3});
  final int index;
  final int count;

  @override
  State<ObWormDots> createState() => _ObWormDotsState();
}

class _ObWormDotsState extends State<ObWormDots> with SingleTickerProviderStateMixin {
  static const pitch = 24.0, first = 12.0, half = 12.0;
  late final ObSpring _l = ObSpring(first - half, w: 14, z: 1);
  late final ObSpring _r = ObSpring(first + half, w: 14, z: 1);
  // Created up front: a lazy ticker would first be created in dispose().
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  double _centre(int i) => first + i * pitch;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    final c = _centre(widget.index);
    _l.x = _l.target = c - half;
    _r.x = _r.target = c + half;
  }

  @override
  void didUpdateWidget(ObWormDots old) {
    super.didUpdateWidget(old);
    if (widget.index == old.index) return;
    final c = _centre(widget.index);
    final forward = c - half > _l.target;
    // The leading end is stiffer: the pill stretches ahead, then contracts.
    (forward ? _r : _l).w = 26;
    (forward ? _l : _r).w = 13;
    _l.target = c - half;
    _r.target = c + half;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero ? 1 / 60 : math.min(0.05, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    final a = _l.step(dt), b = _r.step(dt);
    setState(() {});
    if (!a && !b) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Slide ${widget.index + 1} of ${widget.count}',
        child: CustomPaint(
          size: Size(first * 2 + pitch * (widget.count - 1), 24),
          painter: _WormPainter(_l.x, _r.x, widget.count),
        ),
      );
}

class _WormPainter extends GooPainter {
  _WormPainter(this.left, this.right, this.count) : super(sigma: 1.5);
  final double left, right;
  final int count;

  RRect get _pill => RRect.fromLTRBR(left, 8, math.max(left + 8, right), 16, const Radius.circular(4));

  @override
  EdgeInsets get overflow => const EdgeInsets.all(12);

  // A lime silhouette under the crisp dots: it bridges to a dot only once the
  // gap drops below ~2px, so the pill visibly reaches for the next dot.
  @override
  void paintShapes(Canvas c, Size s) {
    final p = Paint()..color = Ob.lime;
    for (var i = 0; i < count; i++) {
      c.drawCircle(Offset(12 + 24.0 * i, 12), 4, p);
    }
    c.drawRRect(_pill, p);
  }

  @override
  void paintCrisp(Canvas c, Size s) {
    final grey = Paint()..color = Ob.dotGrey;
    for (var i = 0; i < count; i++) {
      c.drawCircle(Offset(12 + 24.0 * i, 12), 4, grey);
    }
    c.drawRRect(_pill, Paint()..color = Ob.lime);
  }

  @override
  bool shouldRepaint(covariant _WormPainter old) => old.left != left || old.right != right;
}
