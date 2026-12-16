import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/models/auth_user.dart';
import 'package:score_caddie/core/services/profile_service.dart';
import 'package:score_caddie/providers/auth_providers.dart';
import 'package:score_caddie/screens/auth/auth_screen.dart';
import 'package:score_caddie/screens/onboarding/onboarding_flow_screen.dart';

/// Walks the setup flow at real phone sizes. Any layout overflow fails the
/// test. Set `OB_SHOTS=<dir>` to also write a PNG of every step.
class _FakeProfiles extends ProfileService {
  _FakeProfiles(super.ref);

  @override
  Future<bool> isUsernameAvailable(String name) async => name != 'taken';
}

final _shots = Platform.environment['OB_SHOTS'];
final _frame = GlobalKey();

Future<void> _loadFonts() async {
  for (final (family, file) in [('SourGummy', 'SourGummy-Variable.ttf'), ('Manrope', 'Manrope-Variable.ttf'), ('Roboto', 'Manrope-Variable.ttf')]) {
    await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file'))).load();
  }
}

Future<void> _settle(WidgetTester tester, [int ms = 1600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  // Let images decode, then draw a frame with them.
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await _settle(tester, 300);
  final boundary = _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!;
  });
  File('$_shots/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<void> _pumpFlow(WidgetTester tester, Size size, {ObEntry entry = ObEntry.role}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream<AuthUser?>.value(null)),
      profileServiceProvider.overrideWith((ref) => _FakeProfiles(ref)),
    ],
    child: MaterialApp(
      home: RepaintBoundary(key: _frame, child: OnboardingFlowScreen(entry: entry)),
    ),
  ));
  await _settle(tester);
}

Future<void> _continue(WidgetTester tester) async {
  await tester.tap(find.text('Continue'));
  await _settle(tester);
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, 200);
}

void main() {
  setUpAll(_loadFonts);

  for (final (label, size) in [('small', const Size(360, 740)), ('large', const Size(393, 852))]) {
    testWidgets('player path lays out at $label size', (tester) async {
      await _pumpFlow(tester, size);
      expect(find.text('How will you use ScoreCaddie?'), findsOneWidget);
      expect(find.text('1 of 4'), findsOneWidget);
      await _shot(tester, '$label-1-role');

      await tester.tap(find.text('I play golf'));
      await _settle(tester);
      await _shot(tester, '$label-2-role-player');
      await _continue(tester);

      expect(find.text('Pick a username'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ab');
      await _settle(tester, 300);
      expect(find.text('At least 3 characters'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'taken');
      await _settle(tester, 900);
      expect(find.text('@taken is taken. Try taken_ke?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ian_love');
      await _settle(tester, 900);
      expect(find.text('@ian_love is yours'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester, 300);
      await _shot(tester, '$label-3-name');
      await _continue(tester);

      expect(find.text('What’s your handicap index?'), findsOneWidget);
      expect(find.text('18.4'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Raise handicap by 0.1'));
      await _settle(tester, 300);
      expect(find.text('18.5'), findsOneWidget);
      await _shot(tester, '$label-4-handicap');
      await tester.tap(find.text('I don’t have one yet'));
      await _settle(tester);
      expect(find.text('Your index appears after three 18-hole rounds.'), findsOneWidget);
      await _shot(tester, '$label-5-handicap-unknown');
      await _continue(tester);

      expect(find.text('Your home club'), findsOneWidget);
      expect(find.text('Finish setup'), findsOneWidget);
      await _shot(tester, '$label-6-club');
      await _dispose(tester);
    });

    testWidgets('coach path lays out at $label size', (tester) async {
      await _pumpFlow(tester, size);
      await tester.tap(find.text('I coach golf'));
      await _settle(tester);
      await _shot(tester, '$label-c1-role-coach');
      await _continue(tester);
      expect(find.text('2 of 8'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'coach_ken');
      await _settle(tester, 900);
      FocusManager.instance.primaryFocus?.unfocus();
      await _continue(tester);

      expect(find.text('What do you coach?'), findsOneWidget);
      await tester.tap(find.text('Putting'));
      await tester.tap(find.text('Short game'));
      await _settle(tester);
      await _shot(tester, '$label-c2-focus');
      await _continue(tester);

      expect(find.text('Who do you coach?'), findsOneWidget);
      await tester.tap(find.text('Beginners'));
      await _settle(tester);
      await _shot(tester, '$label-c3-audience');
      await _continue(tester);

      await tester.tap(find.text('Driving Range'));
      await tester.enterText(find.byType(TextField), '2500');
      await _settle(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await _shot(tester, '$label-c4-service');
      await _continue(tester);

      expect(find.text('About you'), findsWidgets);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '0712345678');
      await tester.enterText(fields.at(1), '6');
      await tester.enterText(fields.at(2), 'PGA pro, patient with beginners.');
      await _settle(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await _shot(tester, '$label-c5-about');
      await _continue(tester);

      expect(find.text('Add a photo of your face'), findsOneWidget);
      await tester.tap(find.text('I’m a certified coach'));
      await _settle(tester);
      expect(find.text('Certification'), findsOneWidget);
      await _shot(tester, '$label-c6-photo');

      // Back keeps the answers.
      await tester.tap(find.bySemanticsLabel('Back'));
      await _settle(tester);
      expect(find.text('About you'), findsWidgets);
      expect(find.text('0712345678'), findsOneWidget);
      await _dispose(tester);
    });

    testWidgets('intro and sign-in lay out at $label size', (tester) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(child: MaterialApp(home: RepaintBoundary(key: _frame, child: const AuthScreen()))));
      await _settle(tester);
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await _shot(tester, '$label-a1-intro');
      await tester.tap(find.text('Next'));
      await _settle(tester);
      await tester.tap(find.text('Next'));
      await _settle(tester);
      expect(find.text('Your club, in your pocket.'), findsOneWidget);
      expect(find.textContaining('Daniel'), findsNothing);
      await _shot(tester, '$label-a2-intro-last');
      await tester.tap(find.text('Get started'));
      await _settle(tester);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      await _shot(tester, '$label-a3-signin');
      await tester.tap(find.text('Create account'));
      await _settle(tester);
      expect(find.text('Create your account'), findsOneWidget);
      expect(find.text('Create account'), findsNWidgets(2)); // the switch and the button
      await _shot(tester, '$label-a4-register');
      await _dispose(tester);
    });
  }
}
