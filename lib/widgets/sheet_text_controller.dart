import 'package:flutter/widgets.dart';

/// Gives a sheet a [TextEditingController] that lives exactly as long as the
/// sheet's widgets.
///
/// Disposing a controller when the sheet's future completes is too early: the
/// future completes as the sheet starts sliding away, while its text field is
/// still on screen, and the app crashes. Build the sheet inside this instead:
///
///   showObSheet(context, (ctx) => SheetTextController(
///     builder: (ctx, c) => ObSheet(child: TextField(controller: c)),
///   ));
class SheetTextController extends StatefulWidget {
  const SheetTextController({super.key, this.text, required this.builder});

  /// Starting text.
  final String? text;
  final Widget Function(BuildContext context, TextEditingController controller) builder;

  @override
  State<SheetTextController> createState() => _SheetTextControllerState();
}

class _SheetTextControllerState extends State<SheetTextController> {
  late final _c = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _c);
}
