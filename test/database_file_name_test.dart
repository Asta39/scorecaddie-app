import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/database/database.dart';

void main() {
  test('a normal build opens the same database file as before', () {
    expect(databaseFileName(demo: false), 'score_caddie.sqlite');
    // Tests build without DEMO_MODE, like a normal build.
    expect(databaseFileName(), 'score_caddie.sqlite');
  });

  test('a demo build opens a file of its own, never the real account database', () {
    expect(databaseFileName(demo: true), 'score_caddie_demo.sqlite');
    expect(databaseFileName(demo: true), isNot(databaseFileName(demo: false)));
  });
}
