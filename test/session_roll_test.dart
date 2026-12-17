import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/screens/provider/session_details_screen.dart';

void main() {
  test('a past roll says Not here for someone who missed it, not Not here yet', () {
    expect(rollSubtitle(here: false, live: false), 'Not here');
    expect(rollSubtitle(here: true, live: false), 'Here');
  });

  test('a live roll still waits for late players', () {
    expect(rollSubtitle(here: false, live: true), 'Not here yet');
    expect(rollSubtitle(here: true, live: true), 'Here');
  });
}
