import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'folio.dart';

/// Emoji in the system's colour emoji font, so ❤️ never falls back to a
/// plain black ♥ from the app's text font.
TextStyle foEmoji(double size) => TextStyle(
      fontSize: size,
      height: 1.15,
      fontFamily: defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS ? 'Apple Color Emoji' : null,
      fontFamilyFallback: const ['Apple Color Emoji', 'Noto Color Emoji', 'Segoe UI Emoji'],
    );

/// One emoji on a post: how many reacted with it, and whether you did.
class FoReaction {
  const FoReaction(this.emoji, this.count, {this.mine = false});
  final String emoji;
  final int count;
  final bool mine;
}

/// A row of emoji reactions, Slack-style. Tap a chip to add or take back
/// yours (the emoji pops and the count rolls up or down), hold it to see who
/// reacted, or tap the smiley to pick a new one from a strip that grows out
/// of the button. Honours reduced motion.
class FoReactionBar extends StatefulWidget {
  const FoReactionBar({super.key, required this.reactions, required this.emojis, required this.onToggle, this.onShowWho, this.trailing});

  /// Only emojis with a count above zero get a chip, in [emojis] order.
  final List<FoReaction> reactions;

  /// What the picker offers.
  final List<String> emojis;
  final ValueChanged<String> onToggle;
  final ValueChanged<String>? onShowWho;

  /// At the end of the row, e.g. a More button.
  final Widget? trailing;

  @override
  State<FoReactionBar> createState() => _FoReactionBarState();
}

class _FoReactionBarState extends State<FoReactionBar> {
  /// Chips that were there before; new ones grow in.
  late Set<String> _seen = {for (final r in widget.reactions) if (r.count > 0) r.emoji};

  @override
  void didUpdateWidget(FoReactionBar old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _seen = {for (final r in widget.reactions) if (r.count > 0) r.emoji};
    });
  }

  void _toggle(String emoji) {
    HapticFeedback.selectionClick();
    widget.onToggle(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final byEmoji = {for (final r in widget.reactions) if (r.count > 0) r.emoji: r};
    final shown = [
      for (final e in widget.emojis) ?byEmoji[e],
      for (final r in byEmoji.values) if (!widget.emojis.contains(r.emoji)) r,
    ];
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: AnimatedSize(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Wrap(
              spacing: 6,
              runSpacing: 8,
              children: [
                for (final r in shown)
                  _Chip(
                    key: ValueKey(r.emoji),
                    r: r,
                    growIn: !_seen.contains(r.emoji),
                    onTap: () => _toggle(r.emoji),
                    onLongPress: widget.onShowWho == null ? null : () => widget.onShowWho!(r.emoji),
                  ),
                _AddButton(emojis: widget.emojis, mine: {for (final r in shown) if (r.mine) r.emoji}, onPick: _toggle),
              ],
            ),
          ),
        ),
        if (widget.trailing case final t?) ...[const SizedBox(width: 8), SizedBox(height: 32, child: Center(child: t))],
      ],
    );
  }
}

// ── A chip ─────────────────────────────────────────────────────────────────

class _Chip extends StatefulWidget {
  const _Chip({super.key, required this.r, required this.growIn, required this.onTap, this.onLongPress});
  final FoReaction r;
  final bool growIn;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> with TickerProviderStateMixin {
  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: widget.growIn ? 0 : 1);
  int _dir = 1;
  bool _down = false;

  static final _popScale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween<double>(begin: 1, end: 1.45).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
    TweenSequenceItem(tween: Tween<double>(begin: 1.45, end: 1).chain(CurveTween(curve: Curves.elasticOut)), weight: 65),
  ]);

  @override
  void initState() {
    super.initState();
    if (widget.growIn) {
      _grow.forward();
      _pop.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(_Chip old) {
    super.didUpdateWidget(old);
    if (widget.r.count != old.r.count) _dir = widget.r.count > old.r.count ? 1 : -1;
    if (widget.r.mine && !old.r.mine && !MediaQuery.disableAnimationsOf(context)) _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final countStyle = Fo.t(15, weight: FontWeight.w600, height: 20 / 15, color: r.mine ? Fo.green : null).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Semantics(
      button: true,
      toggled: r.mine,
      label: '${r.emoji}, ${r.count} ${r.count == 1 ? 'reaction' : 'reactions'}${r.mine ? ', including yours' : ''}',
      onLongPressHint: widget.onLongPress == null ? null : 'See who reacted',
      excludeSemantics: true,
      child: ScaleTransition(
        scale: CurvedAnimation(parent: _grow, curve: Curves.easeOutBack),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  widget.onLongPress!();
                },
          child: AnimatedScale(
            scale: _down ? .94 : 1,
            duration: const Duration(milliseconds: 120),
            child: AnimatedContainer(
              duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: r.mine ? Fo.tint : Fo.fill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: r.mine ? Fo.green : const Color(0x00000000), width: 1.2),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ScaleTransition(
                    scale: _popScale.animate(_pop),
                    child: Text(r.emoji, style: foEmoji(15)),
                  ),
                  const SizedBox(width: 5),
                  ClipRect(
                    child: AnimatedSwitcher(
                      duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (current, previous) => Stack(alignment: Alignment.center, children: [...previous, ?current]),
                      transitionBuilder: (child, anim) {
                        final incoming = child.key == ValueKey(r.count);
                        final from = Offset(0, incoming ? .9 * _dir : -.9 * _dir);
                        return SlideTransition(
                          position: Tween(begin: from, end: Offset.zero).animate(anim),
                          child: FadeTransition(opacity: anim, child: child),
                        );
                      },
                      child: Text('${r.count}', key: ValueKey(r.count), style: countStyle),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── The picker ─────────────────────────────────────────────────────────────

class _AddButton extends StatefulWidget {
  const _AddButton({required this.emojis, required this.mine, required this.onPick});
  final List<String> emojis;
  final Set<String> mine;
  final ValueChanged<String> onPick;

  @override
  State<_AddButton> createState() => _AddButtonState();
}

class _AddButtonState extends State<_AddButton> with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), reverseDuration: const Duration(milliseconds: 150));
  Rect _anchor = Rect.zero;

  static const _cell = 44.0;
  static const _pad = 6.0;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _open() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    // Measured against the overlay the strip is drawn in, not the screen:
    // FitWidth scales the whole app, so screen points would be scaled twice.
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    _anchor = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    HapticFeedback.selectionClick();
    _portal.show();
    _anim.duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 420);
    _anim.forward(from: 0);
  }

  Future<void> _close() async {
    if (!_portal.isShowing) return;
    await _anim.reverse();
    if (mounted && _portal.isShowing) _portal.hide();
  }

  void _pick(String e) {
    if (!widget.mine.contains(e)) widget.onPick(e);
    _close();
  }

  Widget _overlay(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = widget.emojis.length * _cell + _pad * 2;
    const h = _cell + _pad * 2;
    final left = (_anchor.left - _pad).clamp(16.0, mq.size.width - 16 - w);
    final above = _anchor.top - 8 - h > mq.padding.top + 8;
    final top = above ? _anchor.top - 8 - h : _anchor.bottom + 8;
    // Where the strip grows from: the button.
    final origin = Alignment(((_anchor.center.dx - left) / w) * 2 - 1, above ? 1 : -1);
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => _close()),
        ),
        Positioned(
          left: left,
          top: top,
          width: w,
          height: h,
          child: TapRegion(
            onTapOutside: (_) => _close(),
            child: ScaleTransition(
              alignment: origin,
              scale: CurvedAnimation(parent: _anim, curve: const Interval(0, .7, curve: Curves.easeOutBack), reverseCurve: Curves.easeIn),
              child: FadeTransition(
                opacity: CurvedAnimation(parent: _anim, curve: const Interval(0, .3)),
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    padding: const EdgeInsets.all(_pad),
                    decoration: BoxDecoration(
                      color: Fo.sheetCard,
                      borderRadius: BorderRadius.circular(h / 2),
                      boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 24, offset: Offset(0, 8))],
                    ),
                    child: Row(
                      children: [
                        for (final (i, e) in widget.emojis.indexed) _option(e, i),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _option(String e, int i) {
    final n = widget.emojis.length;
    final start = (.12 + i * .07).clamp(0.0, .8);
    final pop = CurvedAnimation(parent: _anim, curve: Interval(start, (start + .45).clamp(0.0, 1.0), curve: Curves.elasticOut), reverseCurve: Curves.easeIn);
    final mine = widget.mine.contains(e);
    return Semantics(
      button: true,
      selected: mine,
      label: mine ? '$e, already yours' : 'React with $e',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pick(e),
        child: SizedBox(
          width: _cell,
          height: _cell,
          child: Center(
            child: ScaleTransition(
              scale: pop,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(shape: BoxShape.circle, color: mine ? Fo.tint : null),
                alignment: Alignment.center,
                child: Text(e, style: foEmoji(n > 6 ? 20 : 24)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _overlay,
      child: Semantics(
        button: true,
        label: 'Add a reaction',
        excludeSemantics: true,
        child: FoPress(
          onTap: () => _portal.isShowing ? _close() : _open(),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
            child: Icon(LucideIcons.smilePlus, size: 17, color: Fo.sec),
          ),
        ),
      ),
    );
  }
}
