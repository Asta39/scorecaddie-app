import 'package:flutter/widgets.dart';

/// Lays the app out no wider than [maxWidth] and scales it up to fill
/// wider phone screens.
///
/// The screens are designed for phones 360–430 points wide. A phone set to a
/// small display size can report much more (a Nothing Phone on its smallest
/// setting gives 592), which stretches every card and banner. Here the app
/// lays out at [maxWidth] and is drawn larger, so it keeps the designed
/// proportions. Tablets and foldables (shortest side 600 or more) are left
/// alone. The phone's text size setting still applies.
class FitWidth extends StatelessWidget {
  const FitWidth({super.key, required this.child});

  final Widget child;

  static const maxWidth = 430.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    if (size.width <= maxWidth || size.shortestSide >= 600) return child;

    final k = size.width / maxWidth;
    final inner = Size(maxWidth, size.height / k);
    return MediaQuery(
      data: mq.copyWith(
        size: inner,
        devicePixelRatio: mq.devicePixelRatio * k,
        padding: mq.padding / k,
        viewPadding: mq.viewPadding / k,
        viewInsets: mq.viewInsets / k,
        systemGestureInsets: mq.systemGestureInsets / k,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(size: inner, child: child),
      ),
    );
  }
}
