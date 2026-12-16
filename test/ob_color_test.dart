import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/screens/onboarding/ob_color.dart';

void main() {
  tearDown(() => ObAppearance.isDark = false);

  test('an ObColor draws its light or dark value with the appearance', () {
    const c = ObColor(Color(0xFFFFFFFF), Color(0xFF1C1C1E));

    ObAppearance.isDark = false;
    expect(c.toARGB32(), 0xFFFFFFFF);

    ObAppearance.isDark = true;
    expect(c.toARGB32(), 0xFF1C1C1E);
    expect(c.withValues(alpha: .5).toARGB32(), const Color(0xFF1C1C1E).withValues(alpha: .5).toARGB32());
  });

  test('dark only follows the phone when the build has dark mode on', () {
    ObAppearance.follow(Brightness.dark);
    // Plain test builds don't define DARK_MODE, so the app stays light.
    expect(ObAppearance.isDark, isFalse);
  });
}
