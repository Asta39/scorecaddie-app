// Color still declares its deprecated members, so a class implementing it
// has to forward them too.
// ignore_for_file: deprecated_member_use

import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';

/// Which palette the app draws with. The app root sets [isDark] from the
/// phone's appearance before building, and rebuilds the whole tree when it
/// changes (see `ScoreCaddieApp`).
class ObAppearance {
  ObAppearance._();

  static bool isDark = false;

  /// What the golfer picked in Settings: 'System', 'Light' or 'Dark'.
  /// The app root listens and redraws when it changes.
  static final choice = ValueNotifier<String>('System');

  /// Follow the golfer's choice, or the phone's setting, when dark mode is
  /// switched on for this build.
  static void follow(Brightness platform) {
    isDark = AppConfig.darkMode &&
        switch (choice.value) {
          'Dark' => true,
          'Light' => false,
          _ => platform == Brightness.dark,
        };
  }
}

/// A colour with a light and a dark value, picked when it is drawn.
///
/// Works like `CupertinoDynamicColor`, but without needing a BuildContext to
/// resolve, so the hundreds of `const` uses of the [Ob] tokens keep working
/// unchanged. Every member forwards to the value for the current appearance.
class ObColor implements Color {
  const ObColor(this.light, this.dark);

  final Color light;
  final Color dark;

  Color get _c => ObAppearance.isDark ? dark : light;

  @override
  double get a => _c.a;
  @override
  double get r => _c.r;
  @override
  double get g => _c.g;
  @override
  double get b => _c.b;
  @override
  ColorSpace get colorSpace => _c.colorSpace;

  @override
  int get value => _c.value;
  @override
  int toARGB32() => _c.toARGB32();
  @override
  int get alpha => _c.alpha;
  @override
  int get red => _c.red;
  @override
  int get green => _c.green;
  @override
  int get blue => _c.blue;
  @override
  double get opacity => _c.opacity;

  @override
  Color withValues({double? alpha, double? red, double? green, double? blue, ColorSpace? colorSpace}) =>
      _c.withValues(alpha: alpha, red: red, green: green, blue: blue, colorSpace: colorSpace);
  @override
  Color withAlpha(int a) => _c.withAlpha(a);
  @override
  Color withOpacity(double opacity) => _c.withOpacity(opacity);
  @override
  Color withRed(int r) => _c.withRed(r);
  @override
  Color withGreen(int g) => _c.withGreen(g);
  @override
  Color withBlue(int b) => _c.withBlue(b);
  @override
  double computeLuminance() => _c.computeLuminance();

  @override
  bool operator ==(Object other) => identical(this, other) || (other is ObColor && other.light == light && other.dark == dark);

  @override
  int get hashCode => Object.hash(light, dark);

  @override
  String toString() => 'ObColor(light: $light, dark: $dark)';
}
