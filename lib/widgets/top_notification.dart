import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../screens/onboarding/ob_style.dart';
import 'folio/folio.dart';

/// A short message that drops in at the top of the screen and goes by itself.
///   TopNotification.showSuccess(context, 'Request sent to David');
///   TopNotification.showError(context, 'Couldn’t send the request.');
class TopNotification {
  static OverlayEntry? _current;

  static void showSuccess(BuildContext context, String message) => _show(context, message, error: false);

  static void showError(BuildContext context, String message) => _show(context, message, error: true);

  static void _show(BuildContext context, String message, {required bool error}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _remove();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Toast(
        message: message,
        error: error,
        onGone: () {
          if (_current == entry) _remove();
        },
      ),
    );
    _current = entry;
    overlay.insert(entry);
    SemanticsService.sendAnnouncement(View.of(context), message, Directionality.maybeOf(context) ?? TextDirection.ltr);
  }

  static void _remove() {
    _current?.remove();
    _current = null;
  }
}

class _Toast extends StatefulWidget {
  const _Toast({required this.message, required this.error, required this.onGone});
  final String message;
  final bool error;
  final VoidCallback onGone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), reverseDuration: const Duration(milliseconds: 220));
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _c.forward();
    // Errors stay a little longer: they usually ask you to do something.
    _timer = Timer(Duration(milliseconds: widget.error ? 4000 : 2600), _leave);
  }

  Future<void> _leave() async {
    if (_leaving || !mounted) return;
    _leaving = true;
    _timer?.cancel();
    await _c.reverse();
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final still = mq.disableAnimations;
    final accent = widget.error ? Fo.destructive : Fo.green;
    final toast = Container(
      constraints: BoxConstraints(minHeight: 48, maxWidth: (mq.size.width - 32).clamp(0, 480)),
      padding: const EdgeInsets.fromLTRB(10, 10, 18, 10),
      decoration: BoxDecoration(
        color: Ob.cardFill,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Fo.sep, width: .5),
        boxShadow: const [
          BoxShadow(color: Color(0x24000000), blurRadius: 24, offset: Offset(0, 10)),
          BoxShadow(color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          child: Icon(widget.error ? LucideIcons.x : LucideIcons.check, size: 16, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(widget.message, maxLines: 3, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
        ),
      ]),
    );

    return Positioned(
      top: mq.padding.top + 8,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            final t = _c.status == AnimationStatus.reverse ? Curves.easeIn.transform(_c.value) : Curves.easeOutBack.transform(_c.value);
            return Opacity(
              opacity: _c.value.clamp(0, 1),
              child: still ? child : Transform.translate(offset: Offset(0, (1 - t) * -24), child: Transform.scale(scale: .94 + .06 * t, child: child)),
            );
          },
          child: Material(
            type: MaterialType.transparency,
            child: Semantics(
              liveRegion: true,
              button: true,
              hint: 'Dismiss',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _leave,
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) < 0) _leave();
                },
                child: toast,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
