import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../screens/onboarding/ob_style.dart';
import 'folio.dart';

/// How far below the safe area a page's content starts, so it clears the
/// pinned top buttons: 12 above, 44 for the buttons, 8 below.
const double kFoTopBarSpace = 64;

/// A round 44pt button for a page's top bar: back, share, filter, call.
class FoRoundButton extends StatelessWidget {
  const FoRoundButton(this.icon, this.label, this.onTap, {super.key, this.badge = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// A small green dot, e.g. "filters are on".
  final bool badge;

  @override
  Widget build(BuildContext context) => FoPress(
        onTap: onTap,
        label: label,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Ob.cardFill,
              shape: BoxShape.circle,
              boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))],
            ),
            child: Icon(icon, size: 20, color: Ob.cream),
          ),
          if (badge)
            Positioned(
              right: 2,
              top: 2,
              child: Container(width: 10, height: 10, decoration: BoxDecoration(color: Fo.green, shape: BoxShape.circle, border: Border.all(color: Ob.bg, width: 2))),
            ),
        ]),
      );
}

/// The top of a pushed page: back on the left, actions on the right. It sits
/// over the page and stays put while the page scrolls, on a short fade of
/// the page colour so content slides away under it.
///
/// Put it last in a [Stack] over the scroll view, and start the scroll
/// view's content [kFoTopBarSpace] below the safe area.
class FoTopBar extends StatelessWidget {
  const FoTopBar({super.key, this.actions = const [], this.onBack, this.showBack = true, this.middle});

  /// Buttons on the right, usually [FoRoundButton]s or a chip.
  final List<Widget> actions;

  /// Defaults to popping the page.
  final VoidCallback? onBack;

  /// Hide back when the page can't go back (e.g. opened as a tab).
  final bool showBack;

  /// Optional centre content, such as a step indicator.
  final Widget? middle;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final canBack = showBack && (onBack != null || context.canPop());
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Stack(children: [
        IgnorePointer(
          child: Container(
            height: top + 64,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .72, 1],
                colors: [Ob.bg, Ob.bg.withValues(alpha: .86), Ob.bg.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, top + 12, 16, 0),
          child: SizedBox(
            height: 44,
            child: Stack(alignment: Alignment.center, children: [
              ?middle,
              Row(children: [
                if (canBack) FoRoundButton(LucideIcons.chevronLeft, 'Back', onBack ?? () => context.pop()),
                const Spacer(),
                for (final (i, a) in actions.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  a,
                ],
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// A pushed page in the folio style: the page background, a list of
/// [children], and a [FoTopBar] that stays put while the list scrolls.
class FoPage extends StatelessWidget {
  const FoPage({
    super.key,
    required this.children,
    this.actions = const [],
    this.onBack,
    this.showBack = true,
    this.onRefresh,
    this.controller,
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 60),
    this.cacheExtent,
  });

  final List<Widget> children;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final bool showBack;

  /// Pull to refresh, when set.
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;

  /// A bar pinned to the bottom, e.g. a Book button.
  final Widget? bottom;

  /// Around the content; the top is added to [kFoTopBarSpace].
  final EdgeInsets padding;

  /// How far past the screen the list builds ahead. Raise it when the page
  /// scrolls to something further down (Scrollable.ensureVisible needs it built).
  final ScrollCacheExtent? cacheExtent;

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
      controller: controller,
      scrollCacheExtent: cacheExtent,
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: padding.copyWith(top: kFoTopBarSpace + padding.top),
      children: children,
    );
    if (onRefresh != null) {
      list = RefreshIndicator.adaptive(edgeOffset: kFoTopBarSpace, onRefresh: onRefresh!, child: list);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Ob.textBase,
          child: Column(children: [
            Expanded(
              child: Stack(children: [
                SafeArea(bottom: false, child: list),
                FoTopBar(actions: actions, onBack: onBack, showBack: showBack),
              ]),
            ),
            ?bottom,
          ]),
        ),
      ),
    );
  }
}
